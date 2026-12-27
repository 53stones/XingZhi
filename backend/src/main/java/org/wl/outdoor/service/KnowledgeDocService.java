package org.wl.outdoor.service;

import com.baomidou.mybatisplus.core.conditions.query.LambdaQueryWrapper;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.util.StringUtils;
import org.springframework.web.multipart.MultipartFile;
import org.wl.outdoor.config.KnowledgeProperties;
import org.wl.outdoor.entity.KnowledgeDoc;
import org.wl.outdoor.mapper.KnowledgeDocMapper;

import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.List;

@Slf4j
@Service
@RequiredArgsConstructor
public class KnowledgeDocService {

    private final KnowledgeDocMapper knowledgeDocMapper;
    private final KnowledgeProperties properties;
    private final KnowledgeTextExtractor knowledgeTextExtractor;
    private final TextChunker textChunker;
    private final EmbeddingClient embeddingClient;
    private final MilvusVectorStore milvusVectorStore;

    public KnowledgeDoc upload(MultipartFile file, String title, String category) {
        if (file == null || file.isEmpty()) {
            throw new RuntimeException("请选择要上传的文件");
        }
        String original = StringUtils.hasText(file.getOriginalFilename())
                ? Paths.get(file.getOriginalFilename()).getFileName().toString()
                : "document";
        if (!KnowledgeTextExtractor.isSupported(original)) {
            throw new RuntimeException("暂不支持该文件格式，目前支持：" + KnowledgeTextExtractor.SUPPORTED_DESCRIPTION);
        }
        String ext = KnowledgeTextExtractor.extensionOf(original);
        String defaultTitle = original.replaceFirst("(?i)\\.[A-Za-z0-9]{1,8}$", "").trim();

        KnowledgeDoc doc = new KnowledgeDoc();
        doc.setTitle(StringUtils.hasText(title) ? title.trim() : (defaultTitle.isEmpty() ? "未命名文档" : defaultTitle));
        doc.setCategory(category == null ? "" : category.trim());
        doc.setFileName(original);
        doc.setFileSize(file.getSize());
        doc.setChunkCount(0);
        doc.setStatus("PROCESSING");
        knowledgeDocMapper.insert(doc);

        try {
            Path dir = Paths.get(properties.getUploadDir()).toAbsolutePath().normalize();
            Files.createDirectories(dir);
            Path target = dir.resolve(doc.getId() + "_" + System.currentTimeMillis() + "." + ext);
            file.transferTo(target.toFile());
            doc.setFilePath(target.toString());
            knowledgeDocMapper.updateById(doc);
        } catch (IOException e) {
            markFailed(doc, "保存文件失败: " + e.getMessage());
            throw new RuntimeException("保存文件失败", e);
        }

        try {
            String text = knowledgeTextExtractor.extract(new File(doc.getFilePath()), original);
            if (!StringUtils.hasText(text)) {
                throw new RuntimeException("未从文档中提取到有效文字（图片型 PDF 请确认已开启 OCR）");
            }
            List<String> chunks = textChunker.split(text);
            if (chunks.isEmpty()) {
                throw new RuntimeException("文档解析后内容为空，无法切分知识片段");
            }
            List<float[]> embeddings = embeddingClient.embed(chunks);

            milvusVectorStore.deleteByDocId(doc.getId());
            milvusVectorStore.insertChunks(doc.getId(), doc.getTitle(), doc.getCategory(), chunks, embeddings);

            doc.setChunkCount(chunks.size());
            doc.setStatus("READY");
            knowledgeDocMapper.updateById(doc);
            log.info("知识文档入库成功: id={}, type={}, title={}, chunks={}", doc.getId(), ext, doc.getTitle(), chunks.size());
            return doc;
        } catch (Exception e) {
            log.error("知识文档入库失败: id={}, err={}", doc.getId(), e.getMessage(), e);
            try {
                milvusVectorStore.deleteByDocId(doc.getId());
            } catch (Exception ignore) {
                // Milvus 可能还没写入
            }
            markFailed(doc, e.getMessage());
            throw new RuntimeException("文档入库失败: " + e.getMessage(), e);
        }
    }

    public List<KnowledgeDoc> list() {
        return knowledgeDocMapper.selectList(new LambdaQueryWrapper<KnowledgeDoc>()
                .orderByDesc(KnowledgeDoc::getId));
    }

    public void delete(Long id) {
        KnowledgeDoc doc = knowledgeDocMapper.selectById(id);
        if (doc == null) {
            throw new RuntimeException("文档不存在");
        }
        milvusVectorStore.deleteByDocId(id);
        knowledgeDocMapper.deleteById(id);
        if (StringUtils.hasText(doc.getFilePath())) {
            try {
                Files.deleteIfExists(Paths.get(doc.getFilePath()));
            } catch (IOException e) {
                log.warn("删除文件失败: {}", doc.getFilePath());
            }
        }
    }

    private void markFailed(KnowledgeDoc doc, String message) {
        doc.setStatus("FAILED");
        String msg = message == null ? "unknown" : message;
        doc.setErrorMsg(msg.length() > 500 ? msg.substring(0, 500) : msg);
        try {
            knowledgeDocMapper.updateById(doc);
        } catch (Exception e) {
            log.warn("更新文档状态失败: {}", e.getMessage());
        }
    }
}
