package org.wl.outdoor.service;

import lombok.extern.slf4j.Slf4j;
import org.jsoup.Jsoup;
import org.jsoup.nodes.Document;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;
import org.w3c.dom.Element;
import org.w3c.dom.NodeList;
import org.xml.sax.InputSource;

import javax.xml.parsers.DocumentBuilder;
import javax.xml.parsers.DocumentBuilderFactory;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.StringReader;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.Deque;
import java.util.Enumeration;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;

/**
 * EPUB 电子书文字提取：按 OPF spine 顺序读取各章节 XHTML/HTML，转为纯文本。
 */
@Slf4j
@Component
public class EpubTextExtractor {
    private static final String CONTAINER_PATH = "META-INF/container.xml";

    public String extract(File epub) throws IOException {
        try (ZipFile zip = new ZipFile(epub)) {
            List<String> chapterPaths = resolveSpinePaths(zip);
            if (chapterPaths.isEmpty()) {
                chapterPaths = fallbackHtmlEntries(zip);
            }
            if (chapterPaths.isEmpty()) {
                throw new RuntimeException("EPUB 中没有找到可读取的章节内容");
            }
            StringBuilder sb = new StringBuilder();
            int successChapters = 0;
            for (String path : chapterPaths) {
                ZipEntry entry = findEntry(zip, path);
                if (entry == null || entry.isDirectory()) {
                    continue;
                }
                try (InputStream in = zip.getInputStream(entry)) {
                    String text = htmlToText(in);
                    if (StringUtils.hasText(text)) {
                        if (sb.length() > 0) {
                            sb.append("\n\n");
                        }
                        sb.append(text);
                        successChapters++;
                    }
                } catch (Exception e) {
                    log.warn("EPUB 章节解析失败: {} - {}", path, e.getMessage());
                }
            }
            if (successChapters == 0) {
                throw new RuntimeException("EPUB 内容为空或不是有效的文字版 EPUB");
            }
            log.info("EPUB 文字提取完成: chapters={}", successChapters);
            return sb.toString().trim();
        }
    }

    private List<String> resolveSpinePaths(ZipFile zip) {
        List<String> result = new ArrayList<>();
        try {
            ZipEntry containerEntry = zip.getEntry(CONTAINER_PATH);
            if (containerEntry == null) {
                return result;
            }
            org.w3c.dom.Document container = parseXml(readAll(zip.getInputStream(containerEntry)));
            String opfPath = null;
            NodeList rootfiles = container.getElementsByTagNameNS("*", "rootfile");
            for (int i = 0; i < rootfiles.getLength(); i++) {
                Element rootfile = (Element) rootfiles.item(i);
                String fullPath = rootfile.getAttribute("full-path");
                if (StringUtils.hasText(fullPath)) {
                    opfPath = normalizeZipPath(fullPath);
                    break;
                }
            }
            if (!StringUtils.hasText(opfPath)) {
                return result;
            }
            ZipEntry opfEntry = findEntry(zip, opfPath);
            if (opfEntry == null) {
                return result;
            }
            org.w3c.dom.Document opf = parseXml(readAll(zip.getInputStream(opfEntry)));
            String baseDir = directoryOf(opfPath);

            Map<String, String> manifest = new HashMap<>();
            NodeList items = opf.getElementsByTagNameNS("*", "item");
            for (int i = 0; i < items.getLength(); i++) {
                Element item = (Element) items.item(i);
                String id = item.getAttribute("id");
                String href = item.getAttribute("href");
                if (StringUtils.hasText(id) && StringUtils.hasText(href)) {
                    manifest.put(id, resolveRelative(baseDir, href));
                }
            }

            NodeList itemrefs = opf.getElementsByTagNameNS("*", "itemref");
            for (int i = 0; i < itemrefs.getLength(); i++) {
                Element itemref = (Element) itemrefs.item(i);
                String idref = itemref.getAttribute("idref");
                String href = manifest.get(idref);
                if (StringUtils.hasText(href)) {
                    result.add(href);
                }
            }
        } catch (Exception e) {
            log.warn("解析 EPUB 目录失败，将扫描全部 HTML 章节: {}", e.getMessage());
        }
        return result;
    }

    private List<String> fallbackHtmlEntries(ZipFile zip) {
        List<String> names = new ArrayList<>();
        Enumeration<? extends ZipEntry> entries = zip.entries();
        while (entries.hasMoreElements()) {
            ZipEntry entry = entries.nextElement();
            if (entry == null || entry.isDirectory()) {
                continue;
            }
            String lower = entry.getName().toLowerCase();
            if (lower.endsWith(".xhtml") || lower.endsWith(".html") || lower.endsWith(".htm")) {
                names.add(entry.getName());
            }
        }
        names.sort(Comparator.naturalOrder());
        return names;
    }

    private String htmlToText(InputStream in) throws IOException {
        Document document = Jsoup.parse(in, null, "");
        document.select("script, style, head, nav, svg").remove();
        document.select("br").append("\\n");
        document.select("p, div, li, h1, h2, h3, h4, h5, h6, tr, blockquote, section, article")
                .prepend("\\n")
                .append("\\n");
        String raw = document.text().replace("\\n", "\n");
        return raw.replace("\r\n", "\n")
                .replace('\r', '\n')
                .replaceAll("[ \\t\\u00A0]+", " ")
                .replaceAll(" *\\n *", "\n")
                .replaceAll("\\n{3,}", "\n\n")
                .trim();
    }

    private org.w3c.dom.Document parseXml(byte[] bytes) throws Exception {
        DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
        factory.setNamespaceAware(true);
        factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
        factory.setFeature("http://xml.org/sax/features/external-general-entities", false);
        factory.setFeature("http://xml.org/sax/features/external-parameter-entities", false);
        factory.setXIncludeAware(false);
        factory.setExpandEntityReferences(false);
        DocumentBuilder builder = factory.newDocumentBuilder();
        builder.setEntityResolver((publicId, systemId) -> new InputSource(new StringReader("")));
        return builder.parse(new ByteArrayInputStream(bytes));
    }

    private static byte[] readAll(InputStream in) throws IOException {
        try (InputStream stream = in) {
            return stream.readAllBytes();
        }
    }

    private static ZipEntry findEntry(ZipFile zip, String path) {
        ZipEntry entry = zip.getEntry(path);
        if (entry != null) {
            return entry;
        }
        String lower = path.toLowerCase();
        Enumeration<? extends ZipEntry> entries = zip.entries();
        while (entries.hasMoreElements()) {
            ZipEntry candidate = entries.nextElement();
            if (candidate.getName().toLowerCase().equals(lower)) {
                return candidate;
            }
        }
        return null;
    }

    private static String directoryOf(String path) {
        int slash = path.lastIndexOf('/');
        return slash <= 0 ? "" : path.substring(0, slash);
    }

    private static String resolveRelative(String baseDir, String href) {
        String cleaned = href;
        int hash = cleaned.indexOf('#');
        if (hash >= 0) {
            cleaned = cleaned.substring(0, hash);
        }
        int query = cleaned.indexOf('?');
        if (query >= 0) {
            cleaned = cleaned.substring(0, query);
        }
        try {
            cleaned = URLDecoder.decode(cleaned.replace("+", "%2B"), StandardCharsets.UTF_8);
        } catch (Exception ignored) {
            // 保留原始路径
        }
        if (StringUtils.hasText(baseDir)) {
            cleaned = baseDir + "/" + cleaned;
        }
        return normalizeZipPath(cleaned);
    }

    private static String normalizeZipPath(String raw) {
        String path = raw.replace('\\', '/');
        while (path.startsWith("/")) {
            path = path.substring(1);
        }
        Deque<String> stack = new ArrayDeque<>();
        for (String segment : path.split("/")) {
            if (segment.isEmpty() || ".".equals(segment)) {
                continue;
            }
            if ("..".equals(segment)) {
                if (!stack.isEmpty()) {
                    stack.removeLast();
                }
            } else {
                stack.addLast(segment);
            }
        }
        return String.join("/", stack);
    }
}
