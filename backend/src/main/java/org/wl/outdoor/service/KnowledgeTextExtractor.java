package org.wl.outdoor.service;

import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.jsoup.Jsoup;
import org.jsoup.nodes.Document;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;
import org.w3c.dom.Element;
import org.w3c.dom.Node;
import org.w3c.dom.NodeList;
import org.xml.sax.InputSource;

import javax.xml.parsers.DocumentBuilder;
import javax.xml.parsers.DocumentBuilderFactory;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.Charset;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.List;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;

/**
 * 知识库文档文字提取统一入口：按文件扩展名分发到 PDF / EPUB / TXT / Markdown / HTML / DOCX / 图片 OCR。
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class KnowledgeTextExtractor {
    public static final List<String> SUPPORTED_EXTENSIONS = List.of(
            "pdf", "epub", "txt", "md", "markdown", "html", "htm", "xhtml", "docx",
            "png", "jpg", "jpeg", "webp"
    );
    public static final String SUPPORTED_DESCRIPTION = "PDF、EPUB、TXT、MD、HTML、DOCX、PNG、JPG、WebP";

    private static final String WORD_NS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main";
    private static final Charset GB18030 = Charset.forName("GB18030");

    private final PdfTextExtractor pdfTextExtractor;
    private final EpubTextExtractor epubTextExtractor;
    private final OcrClient ocrClient;

    public static String extensionOf(String filename) {
        if (!StringUtils.hasText(filename)) {
            return "";
        }
        String lower = filename.trim().toLowerCase();
        int dot = lower.lastIndexOf('.');
        return dot < 0 || dot == lower.length() - 1 ? "" : lower.substring(dot + 1);
    }

    public static boolean isSupported(String filename) {
        return SUPPORTED_EXTENSIONS.contains(extensionOf(filename));
    }

    public String extract(File file, String originalFilename) throws IOException {
        String ext = extensionOf(originalFilename);
        return switch (ext) {
            case "pdf" -> pdfTextExtractor.extract(file);
            case "epub" -> epubTextExtractor.extract(file);
            case "txt", "md", "markdown" -> cleanText(decodeText(Files.readAllBytes(file.toPath())));
            case "html", "htm", "xhtml" -> htmlToText(decodeText(Files.readAllBytes(file.toPath())));
            case "docx" -> extractDocx(file);
            case "png", "jpg", "jpeg", "webp" -> extractImage(file, ext);
            default -> throw new RuntimeException("暂不支持该文件格式（." + (ext.isEmpty() ? "未知" : ext)
                    + "），目前支持：" + SUPPORTED_DESCRIPTION);
        };
    }

    private String extractImage(File file, String ext) throws IOException {
        if (!ocrClient.isEnabled()) {
            throw new RuntimeException("图片文件（." + ext + "）需要开启 OCR 才能解析，请先配置 knowledge.ocr 后重试");
        }
        String mediaType = switch (ext) {
            case "png" -> "image/png";
            case "webp" -> "image/webp";
            default -> "image/jpeg";
        };
        String text = cleanText(ocrClient.recognize(Files.readAllBytes(file.toPath()), mediaType));
        if (!StringUtils.hasText(text)) {
            throw new RuntimeException("图片中未识别到文字");
        }
        return text;
    }

    private String extractDocx(File file) throws IOException {
        try (ZipFile zip = new ZipFile(file)) {
            ZipEntry entry = findZipEntry(zip, "word/document.xml");
            if (entry == null) {
                throw new RuntimeException("不是有效的 DOCX 文件（缺少 word/document.xml）");
            }
            org.w3c.dom.Document document;
            try {
                document = parseXml(zip.getInputStream(entry));
            } catch (Exception e) {
                throw new RuntimeException("解析 DOCX 失败: " + e.getMessage(), e);
            }
            StringBuilder result = new StringBuilder();
            NodeList paragraphs = document.getElementsByTagNameNS(WORD_NS, "p");
            for (int i = 0; i < paragraphs.getLength(); i++) {
                Element paragraph = (Element) paragraphs.item(i);
                StringBuilder line = new StringBuilder();
                appendDocxText(paragraph, line);
                String text = line.toString().replace('\u00A0', ' ').trim();
                if (!text.isEmpty()) {
                    result.append(text).append('\n');
                }
            }
            String cleaned = cleanText(result.toString());
            if (!StringUtils.hasText(cleaned)) {
                throw new RuntimeException("DOCX 中没有提取到有效文字");
            }
            return cleaned;
        }
    }

    private static ZipEntry findZipEntry(ZipFile zip, String name) {
        String target = normalizeEntryName(name);
        ZipEntry direct = zip.getEntry(target);
        if (direct != null) {
            return direct;
        }
        java.util.Enumeration<? extends ZipEntry> entries = zip.entries();
        while (entries.hasMoreElements()) {
            ZipEntry candidate = entries.nextElement();
            if (normalizeEntryName(candidate.getName()).equalsIgnoreCase(target)) {
                return candidate;
            }
        }
        return null;
    }

    private static String normalizeEntryName(String name) {
        String normalized = name.replace('\\', '/');
        while (normalized.startsWith("/")) {
            normalized = normalized.substring(1);
        }
        return normalized;
    }

    private void appendDocxText(Node node, StringBuilder out) {
        if (node == null) {
            return;
        }
        if (node.getNodeType() == Node.ELEMENT_NODE) {
            String localName = node.getLocalName() == null ? node.getNodeName() : node.getLocalName();
            if ("t".equals(localName)) {
                out.append(node.getTextContent());
                return;
            }
            if ("tab".equals(localName)) {
                out.append('\t');
                return;
            }
            if ("br".equals(localName) || "cr".equals(localName)) {
                out.append('\n');
                return;
            }
        }
        NodeList children = node.getChildNodes();
        for (int i = 0; i < children.getLength(); i++) {
            appendDocxText(children.item(i), out);
        }
    }

    private String htmlToText(String html) {
        Document document = Jsoup.parse(html);
        document.select("script, style, head, nav, svg").remove();
        document.select("br").append("\\n");
        document.select("p, div, li, h1, h2, h3, h4, h5, h6, tr, blockquote, section, article")
                .prepend("\\n")
                .append("\\n");
        String raw = document.text().replace("\\n", "\n").replaceAll(" *\\n *", "\n");
        return cleanText(raw);
    }

    private String decodeText(byte[] bytes) {
        if (bytes == null || bytes.length == 0) {
            return "";
        }
        if (bytes.length >= 3 && (bytes[0] & 0xFF) == 0xEF && (bytes[1] & 0xFF) == 0xBB && (bytes[2] & 0xFF) == 0xBF) {
            return new String(bytes, 3, bytes.length - 3, StandardCharsets.UTF_8);
        }
        if (bytes.length >= 2 && (bytes[0] & 0xFF) == 0xFF && (bytes[1] & 0xFF) == 0xFE) {
            return new String(bytes, 2, bytes.length - 2, StandardCharsets.UTF_16LE);
        }
        if (bytes.length >= 2 && (bytes[0] & 0xFF) == 0xFE && (bytes[1] & 0xFF) == 0xFF) {
            return new String(bytes, 2, bytes.length - 2, StandardCharsets.UTF_16BE);
        }
        try {
            return StandardCharsets.UTF_8.newDecoder()
                    .onMalformedInput(CodingErrorAction.REPORT)
                    .onUnmappableCharacter(CodingErrorAction.REPORT)
                    .decode(ByteBuffer.wrap(bytes))
                    .toString();
        } catch (CharacterCodingException e) {
            // 中文 TXT 常见 GBK/GB2312 编码，统一按兼容性更好的 GB18030 解码
            return new String(bytes, GB18030);
        }
    }

    private org.w3c.dom.Document parseXml(java.io.InputStream in) throws Exception {
        DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
        factory.setNamespaceAware(true);
        factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
        factory.setFeature("http://xml.org/sax/features/external-general-entities", false);
        factory.setFeature("http://xml.org/sax/features/external-parameter-entities", false);
        factory.setXIncludeAware(false);
        factory.setExpandEntityReferences(false);
        DocumentBuilder builder = factory.newDocumentBuilder();
        builder.setEntityResolver((publicId, systemId) -> new InputSource(new StringReader("")));
        return builder.parse(new ByteArrayInputStream(in.readAllBytes()));
    }

    private String cleanText(String raw) {
        if (raw == null) {
            return "";
        }
        return raw.replace("\r\n", "\n")
                .replace('\r', '\n')
                .replace('\u00A0', ' ')
                .replaceAll("[ \\t]+\\n", "\n")
                .replaceAll("[ \\t]{2,}", " ")
                .replaceAll("\\n{3,}", "\n\n")
                .trim();
    }
}
