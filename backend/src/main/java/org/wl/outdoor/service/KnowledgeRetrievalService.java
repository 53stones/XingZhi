package org.wl.outdoor.service;

import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.util.StringUtils;
import org.wl.outdoor.config.KnowledgeProperties;
import org.wl.outdoor.vo.KnowledgeHitVO;

import java.util.Collections;
import java.util.List;

/**
 * 知识库混合检索：把用户问题转成 dense 向量，再和 BM25 稀疏检索做 RRF 融合。
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class KnowledgeRetrievalService {

    private final KnowledgeProperties properties;
    private final EmbeddingClient embeddingClient;
    private final MilvusVectorStore milvusVectorStore;

    /**
     * 检索知识库；知识库关闭或调用失败时返回空列表（不抛出异常，保证 Agent 主流程可用）。
     */
    public List<KnowledgeHitVO> search(String query, String category) {
        if (!properties.isEnabled() || !StringUtils.hasText(query)) {
            return Collections.emptyList();
        }
        KnowledgeProperties.Retrieval cfg = properties.getRetrieval();
        try {
            int topK = Math.max(1, cfg.getTopK());
            int candidateK = Math.max(topK, Math.max(1, cfg.getCandidateK()));
            float[] queryVector = embeddingClient.embedOne(query.trim());
            return milvusVectorStore.hybridSearch(
                    queryVector,
                    query.trim(),
                    category,
                    topK,
                    candidateK,
                    cfg.getRanker(),
                    clampWeight(cfg.getDenseWeight()),
                    clampWeight(cfg.getSparseWeight())
            );
        } catch (Exception e) {
            log.warn("知识库检索失败，降级为不注入参考资料: {}", e.getMessage());
            return Collections.emptyList();
        }
    }

    /**
     * 组装给大模型的参考资料文本；没有命中返回空字符串。
     */
    public String buildContext(String query) {
        List<KnowledgeHitVO> hits = search(query, null);
        if (hits.isEmpty()) {
            return "";
        }
        StringBuilder sb = new StringBuilder();
        int index = 1;
        for (KnowledgeHitVO hit : hits) {
            if (!StringUtils.hasText(hit.getContent())) {
                continue;
            }
            sb.append("【").append(index++).append(". ")
                    .append(StringUtils.hasText(hit.getTitle()) ? hit.getTitle() : "未命名文档");
            if (StringUtils.hasText(hit.getCategory())) {
                sb.append(" / ").append(hit.getCategory());
            }
            sb.append("】\n").append(hit.getContent().trim()).append("\n---\n");
        }
        return sb.toString().trim();
    }

    /** Milvus WeightedRanker 要求权重在 [0, 1] 之间 */
    private static float clampWeight(float weight) {
        if (Float.isNaN(weight)) {
            return 0.5f;
        }
        return Math.max(0f, Math.min(1f, weight));
    }
}
