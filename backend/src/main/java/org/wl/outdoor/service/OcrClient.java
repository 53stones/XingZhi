package org.wl.outdoor.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.annotation.PostConstruct;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;
import org.springframework.web.client.HttpStatusCodeException;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestTemplate;
import org.wl.outdoor.config.KnowledgeProperties;

import java.util.ArrayList;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * 图片文字识别（OCR）：调用 OpenAI 兼容的多模态对话接口，使用硅基流动免费的 PaddleOCR-VL 等模型。
 */
@Slf4j
@Component
public class OcrClient {
    private static final String OCR_PROMPT =
            "请把图片中的所有文字完整转写为纯文本，保持原有顺序和段落，不要添加解释、标题或 Markdown 标记。";

    private final KnowledgeProperties properties;
    private final ObjectMapper objectMapper;
    private RestTemplate restTemplate;

    public OcrClient(KnowledgeProperties properties, ObjectMapper objectMapper) {
        this.properties = properties;
        this.objectMapper = objectMapper;
    }

    @PostConstruct
    void init() {
        int timeout = Math.max(10, Math.min(300, properties.getOcr().getTimeoutSeconds()));
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(5000);
        factory.setReadTimeout(timeout * 1000);
        this.restTemplate = new RestTemplate(factory);
    }

    public boolean isEnabled() {
        KnowledgeProperties.Ocr cfg = properties.getOcr();
        return cfg.isEnabled()
                && StringUtils.hasText(cfg.getApiUrl())
                && StringUtils.hasText(cfg.getModel())
                && StringUtils.hasText(resolveApiKey());
    }

    private String resolveApiKey() {
        KnowledgeProperties.Ocr cfg = properties.getOcr();
        if (StringUtils.hasText(cfg.getApiKey())) {
            return cfg.getApiKey();
        }
        return properties.getEmbedding().getApiKey();
    }

    /**
     * 识别单张图片中的文字。失败时抛出 IllegalStateException，由调用方决定报错还是降级。
     */
    public String recognize(byte[] imageBytes, String mediaType) {
        if (!isEnabled()) {
            throw new IllegalStateException("OCR 未启用或未配置 api-url / api-key / model");
        }
        if (imageBytes == null || imageBytes.length == 0) {
            return "";
        }
        KnowledgeProperties.Ocr cfg = properties.getOcr();
        String model = cfg.getModel().trim();
        try {
            String dataUrl = "data:" + mediaType + ";base64," + Base64.getEncoder().encodeToString(imageBytes);
            List<Map<String, Object>> parts = new ArrayList<>();
            parts.add(Map.of("type", "image_url", "image_url", Map.of("url", dataUrl)));
            parts.add(Map.of("type", "text", "text", OCR_PROMPT));

            Map<String, Object> body = new LinkedHashMap<>();
            body.put("model", model);
            body.put("messages", List.of(Map.of("role", "user", "content", parts)));
            body.put("max_tokens", 4096);
            body.put("temperature", 0);
            body.put("stream", false);

            HttpHeaders headers = new HttpHeaders();
            headers.setContentType(MediaType.APPLICATION_JSON);
            headers.setBearerAuth(resolveApiKey());

            String response = restTemplate.postForObject(
                    cfg.getApiUrl(),
                    new HttpEntity<>(body, headers),
                    String.class
            );
            String text = parseReply(response);
            log.debug("OCR 完成: model={}, chars={}", model, text.length());
            return text;
        } catch (HttpStatusCodeException ex) {
            String detail = abbreviate(ex.getResponseBodyAsString(), 300);
            log.error("OCR 请求失败: model={}, status={}, body={}", model, ex.getStatusCode(), detail);
            String message = extractErrorMessage(ex.getResponseBodyAsString());
            throw new IllegalStateException("OCR 接口返回错误（" + ex.getStatusCode().value() + "）"
                    + (StringUtils.hasText(message) ? ": " + message : ""), ex);
        } catch (RestClientException ex) {
            log.error("OCR 请求失败: model={}, error={}", model, ex.getMessage());
            throw new IllegalStateException("OCR 请求失败: " + ex.getMessage(), ex);
        } catch (IllegalStateException ex) {
            throw ex;
        } catch (Exception ex) {
            log.error("OCR 调用异常: model={}, error={}", model, ex.getMessage(), ex);
            throw new IllegalStateException("OCR 调用异常: " + ex.getMessage(), ex);
        }
    }

    private String parseReply(String response) throws Exception {
        if (!StringUtils.hasText(response)) {
            throw new IllegalStateException("OCR 返回为空");
        }
        JsonNode root = objectMapper.readTree(response);
        JsonNode choices = root.path("choices");
        if (!choices.isArray() || choices.isEmpty()) {
            String error = root.path("error").path("message").asText(root.path("message").asText(""));
            throw new IllegalStateException("OCR 返回格式异常: " + abbreviate(error, 200));
        }
        JsonNode content = choices.get(0).path("message").path("content");
        String text = "";
        if (content.isTextual()) {
            text = content.asText();
        } else if (content.isArray()) {
            StringBuilder sb = new StringBuilder();
            for (JsonNode part : content) {
                if (part.has("text")) {
                    sb.append(part.path("text").asText(""));
                } else if (part.has("content")) {
                    sb.append(part.path("content").asText(""));
                }
            }
            text = sb.toString();
        }
        return clean(text);
    }

    private String clean(String raw) {
        if (raw == null) {
            return "";
        }
        String text = raw.replaceAll("(?s)\\u003cthink\\u003e.*?\\u003c/think\\u003e", "").trim();
        // 去掉模型偶尔添加的整段 Markdown 代码围栏
        if (text.startsWith("```") && text.endsWith("```") && text.length() > 6) {
            int firstLineEnd = text.indexOf('\n');
            if (firstLineEnd > 0) {
                String inner = text.substring(firstLineEnd + 1, text.length() - 3).trim();
                if (StringUtils.hasText(inner)) {
                    text = inner;
                }
            }
        }
        return text.replace("\r\n", "\n")
                .replace('\r', '\n')
                .replaceAll("[ \\t\\u00A0]+", " ")
                .replaceAll("\\n{3,}", "\n\n")
                .trim();
    }

    private String extractErrorMessage(String body) {
        if (!StringUtils.hasText(body)) {
            return "";
        }
        try {
            JsonNode root = objectMapper.readTree(body);
            if (root.has("error")) {
                JsonNode error = root.path("error");
                if (error.isTextual()) {
                    return error.asText();
                }
                String message = error.path("message").asText("");
                if (StringUtils.hasText(message)) {
                    return message;
                }
            }
            if (root.has("message")) {
                return root.path("message").asText("");
            }
        } catch (Exception ignored) {
            // 响应不是 JSON 时直接截取原文
        }
        return abbreviate(body, 200);
    }

    private static String abbreviate(String text, int maxLength) {
        if (!StringUtils.hasText(text)) {
            return "";
        }
        String oneLine = text.replaceAll("\\s+", " ").trim();
        return oneLine.length() <= maxLength ? oneLine : oneLine.substring(0, maxLength) + "...";
    }
}
