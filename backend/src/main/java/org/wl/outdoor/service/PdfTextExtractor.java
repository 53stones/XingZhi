package org.wl.outdoor.service;

import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.apache.pdfbox.Loader;
import org.apache.pdfbox.pdmodel.PDDocument;
import org.apache.pdfbox.rendering.ImageType;
import org.apache.pdfbox.rendering.PDFRenderer;
import org.apache.pdfbox.text.PDFTextStripper;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;
import org.wl.outdoor.config.KnowledgeProperties;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;

/**
 * PDF 文字提取：优先读取文字层；某页文字过少（扫描页/图片页）时自动渲染成图片并调用 OCR。
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class PdfTextExtractor {

    private final OcrClient ocrClient;
    private final KnowledgeProperties properties;

    public String extract(File pdf) throws IOException {
        try (PDDocument document = Loader.loadPDF(pdf)) {
            int pageCount = document.getNumberOfPages();
            if (pageCount <= 0) {
                return "";
            }
            KnowledgeProperties.Ocr ocrCfg = properties.getOcr();
            boolean ocrEnabled = ocrClient.isEnabled();
            int minChars = Math.max(1, ocrCfg.getMinTextCharsPerPage());
            int maxOcrPages = Math.max(1, ocrCfg.getMaxPages());
            PDFTextStripper stripper = createStripper();
            PDFRenderer renderer = null;

            List<String> parts = new ArrayList<>();
            int ocrUsed = 0;
            int skippedByLimit = 0;
            int lowTextPages = 0;
            int ocrFailed = 0;

            for (int page = 1; page <= pageCount; page++) {
                stripper.setStartPage(page);
                stripper.setEndPage(page);
                String pageText;
                try {
                    pageText = clean(stripper.getText(document));
                } catch (Exception e) {
                    log.warn("PDF 第 {} 页文字层读取失败，将尝试 OCR: {}", page, e.getMessage());
                    pageText = "";
                }

                if (countVisibleChars(pageText) < minChars) {
                    lowTextPages++;
                    if (ocrEnabled && ocrUsed < maxOcrPages) {
                        try {
                            if (renderer == null) {
                                renderer = new PDFRenderer(document);
                            }
                            byte[] image = renderPage(renderer, page - 1, ocrCfg.getDpi());
                            String ocrText = clean(ocrClient.recognize(image, "image/jpeg"));
                            ocrUsed++;
                            if (StringUtils.hasText(ocrText)) {
                                parts.add(ocrText);
                                continue;
                            }
                            log.warn("PDF 第 {} 页 OCR 未识别到文字", page);
                        } catch (Exception e) {
                            ocrFailed++;
                            log.warn("PDF 第 {} 页 OCR 失败: {}", page, e.getMessage());
                        }
                    } else if (ocrEnabled) {
                        skippedByLimit++;
                    }
                }
                if (StringUtils.hasText(pageText)) {
                    parts.add(pageText);
                }
            }

            if (parts.isEmpty()) {
                if (lowTextPages > 0 && !ocrEnabled) {
                    throw new RuntimeException("该 PDF 没有可提取的文字，可能是扫描版/图片型 PDF。请开启 knowledge.ocr.enabled 并配置 OCR 接口后重试，或上传带文字层的 PDF/EPUB。");
                }
                if (lowTextPages > 0) {
                    throw new RuntimeException("该 PDF 可能是扫描版/图片型 PDF，OCR 未能识别出文字"
                            + (ocrFailed > 0 ? "（OCR 接口调用失败，请检查后端日志、OCR 配置与网络）" : "")
                            + "，请稍后重试或上传带文字层的文档");
                }
                throw new RuntimeException("PDF 内容为空，未提取到有效文字");
            }

            if (skippedByLimit > 0) {
                log.warn("PDF 共 {} 页，扫描页超过 OCR 上限 max-pages={}，已跳过 {} 页（可调大 knowledge.ocr.max-pages）",
                        pageCount, maxOcrPages, skippedByLimit);
            }
            if (ocrUsed > 0) {
                log.info("PDF 文字提取完成: pages={}, ocrPages={}, ocrFailed={}, skippedByLimit={}",
                        pageCount, ocrUsed, ocrFailed, skippedByLimit);
            }
            return clean(String.join("\n\n", parts));
        }
    }

    private PDFTextStripper createStripper() throws IOException {
        PDFTextStripper stripper = new PDFTextStripper();
        stripper.setSortByPosition(true);
        stripper.setLineSeparator("\n");
        stripper.setParagraphEnd("\n");
        return stripper;
    }

    private byte[] renderPage(PDFRenderer renderer, int pageIndex, int dpi) throws IOException {
        int safeDpi = Math.max(72, Math.min(300, dpi));
        BufferedImage image = renderer.renderImageWithDPI(pageIndex, safeDpi, ImageType.RGB);
        try (ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            ImageIO.write(image, "jpg", out);
            return out.toByteArray();
        } finally {
            image.flush();
        }
    }

    private static int countVisibleChars(String text) {
        if (text == null) {
            return 0;
        }
        int count = 0;
        for (int i = 0; i < text.length(); i++) {
            if (!Character.isWhitespace(text.charAt(i))) {
                count++;
            }
        }
        return count;
    }

    private String clean(String raw) {
        if (raw == null) {
            return "";
        }
        return raw.replace("\r\n", "\n")
                .replace('\r', '\n')
                .replaceAll("[ \\t\\u00A0]+", " ")
                .replaceAll("\\n{3,}", "\n\n")
                .trim();
    }
}
