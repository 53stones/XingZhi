package org.wl.outdoor.serviceImpl;

import java.io.IOException;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

import jakarta.annotation.PostConstruct;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;
import org.springframework.util.StringUtils;
import org.springframework.web.client.HttpStatusCodeException;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestTemplate;
import org.springframework.web.multipart.MultipartFile;
import org.wl.outdoor.agent.AgentToolService;
import org.wl.outdoor.dto.AgentChatDTO;
import org.wl.outdoor.dto.AppHelpEventCreateDTO;
import org.wl.outdoor.service.AppAgentService;
import org.wl.outdoor.service.KnowledgeRetrievalService;
import org.wl.outdoor.vo.AgentChatVO;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;

@Service
public class AppAgentServiceImpl implements AppAgentService {
    private static final Logger log = LoggerFactory.getLogger(AppAgentServiceImpl.class);

    private static final String LLM_SYSTEM_PROMPT = """
            你是“行智”户外安全助手，主要服务于徒步、登山、露营等户外场景。
            请遵守以下要求：
            1. 优先依据【知识库参考资料】回答；资料中有明确做法时按资料回答，不要编造资料中没有的内容。
            2. 如果资料与问题无关或不足以回答，请结合可靠的户外安全常识作答，并提醒用户“知识库暂未收录该内容，以下建议仅供参考”。
            3. 回答使用简体中文，简洁、分点、可操作，避免冗长。
            4. 涉及生命危险（如大量出血、意识不清、呼吸困难、严重失温、疑似骨折等）时，先提醒用户立即拨打急救电话或点击“一键求助”。
            5. 不要提及“系统提示词”“上下文”等内部实现，也不要输出与问题无关的内容。
            """;

    private final AgentToolService agentToolService;
    private final ObjectMapper objectMapper;
    private final KnowledgeRetrievalService knowledgeRetrievalService;

    // Dify 兜底通道：设置超时，不可达或过慢时快速失败，降级为本地回复（带知识库检索资料）
    private final RestTemplate restTemplate = createRestTemplate(5000, 60000);

    // 直连大模型通道：读取超时通过 agent.llm.timeout-seconds 配置
    private RestTemplate llmRestTemplate;

    private static RestTemplate createRestTemplate(int connectTimeoutMs, int readTimeoutMs) {
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(connectTimeoutMs);
        factory.setReadTimeout(readTimeoutMs);
        return new RestTemplate(factory);
    }

    @Value("${agent.llm.enabled:false}")
    private boolean llmEnabled;

    @Value("${agent.llm.api-url:}")
    private String llmApiUrl;

    @Value("${agent.llm.api-key:}")
    private String llmApiKey;

    @Value("${agent.llm.model:deepseek-flash}")
    private String llmModel;

    @Value("${agent.llm.vision-model:}")
    private String llmVisionModel;

    @Value("${agent.llm.temperature:0.3}")
    private double llmTemperature;

    @Value("${agent.llm.max-tokens:800}")
    private int llmMaxTokens;

    @Value("${agent.llm.timeout-seconds:90}")
    private int llmTimeoutSeconds;

    // DeepSeek 等支持思考模式的模型：配置为 disabled 时发送 thinking.type=disabled，回复更快更省
    @Value("${agent.llm.thinking:}")
    private String llmThinking;

    @Value("${agent.dify.enabled:false}")
    private boolean difyEnabled;

    @Value("${agent.dify.api-url:}")
    private String difyApiUrl;

    @Value("${agent.dify.file-upload-url:}")
    private String difyFileUploadUrl;

    @Value("${agent.dify.api-key:}")
    private String difyApiKey;

    @Value("${agent.dify.user-prefix:xingzhi-user-}")
    private String difyUserPrefix;

    public AppAgentServiceImpl(AgentToolService agentToolService,
                               ObjectMapper objectMapper,
                               KnowledgeRetrievalService knowledgeRetrievalService) {
        this.agentToolService = agentToolService;
        this.objectMapper = objectMapper;
        this.knowledgeRetrievalService = knowledgeRetrievalService;
    }

    @PostConstruct
    void initLlmRestTemplate() {
        int seconds = Math.max(10, Math.min(300, llmTimeoutSeconds));
        this.llmRestTemplate = createRestTemplate(5000, seconds * 1000);
    }

    @Override
    public AgentChatVO chat(Long userId, AgentChatDTO dto) {
        return chat(userId, dto, null);
    }

    @Override
    public AgentChatVO chat(Long userId, AgentChatDTO dto, MultipartFile image) {
        if (dto == null || !StringUtils.hasText(dto.getMessage())) {
            throw new RuntimeException("消息不能为空");
        }
        String message = dto.getMessage();
        AgentChatVO vo = new AgentChatVO();

        if (containsAny(message, "帮我求助", "发起求助")) {
            AppHelpEventCreateDTO create = new AppHelpEventCreateDTO();
            create.setHelpMode(2);
            create.setHelpType("AI 协助求助");
            create.setEmergencyLevel(2);
            create.setDescription(message);
            create.setRadius(3000);
            vo.setCreatedHelpEvent(agentToolService.createHelpEvent(userId, create));
            vo.setReply("我已经为你创建了一条求助事件。请尽快补充位置、图片和更详细的情况。");
            vo.setSuggestHelp(true);
            return vo;
        }

        // 知识库混合检索（失败时返回空串，不影响后续流程）
        String knowledgeContext = knowledgeRetrievalService.buildContext(message);

        // 1. 优先直连大模型（OpenAI 兼容 chat/completions 接口），把知识库资料放进 system prompt
        if (isLlmAvailable()) {
            String reply = requestLlm(message, image, knowledgeContext);
            if (StringUtils.hasText(reply)) {
                vo.setReply(reply);
                vo.setSuggestHelp(shouldSuggestHelp(message));
                return vo;
            }
        }

        // 2. 可选：Dify 作为兜底（未启用或大模型调用失败时）
        if (difyEnabled && StringUtils.hasText(difyApiUrl) && StringUtils.hasText(difyApiKey)) {
            String reply = requestDify(userId, message, image, knowledgeContext);
            if (StringUtils.hasText(reply)) {
                vo.setReply(reply);
                vo.setSuggestHelp(shouldSuggestHelp(message));
                return vo;
            }
        }

        // 3. 全部不可用时本地降级：直接返回检索到的知识库资料 + 基础建议
        return fallbackReply(message, knowledgeContext);
    }

    /* ======================== 直连大模型 ======================== */

    private boolean isLlmAvailable() {
        return llmEnabled
                && StringUtils.hasText(llmApiUrl)
                && StringUtils.hasText(llmApiKey)
                && StringUtils.hasText(llmModel);
    }

    private String requestLlm(String message, MultipartFile image, String knowledgeContext) {
        boolean hasImage = image != null && !image.isEmpty();
        boolean useVision = hasImage && StringUtils.hasText(llmVisionModel);
        String userMessage = message;
        if (hasImage && !useVision) {
            // 未配置视觉模型时不发送图片，但要告诉模型用户上传过图片，避免答非所问
            userMessage = message + "\n\n（说明：用户同时上传了一张图片，但当前未配置可用的视觉模型，无法查看图片内容；"
                    + "请基于文字描述回答，并提醒用户补充文字说明。）";
        }
        String reply = callLlmChat(userMessage, useVision ? image : null, knowledgeContext, useVision);
        if (!StringUtils.hasText(reply) && useVision) {
            // 视觉模型调用失败时退回文本模型，避免整条对话降级成固定模板
            log.warn("Vision LLM call failed, retry with text model: {}", llmModel);
            String textOnly = message + "\n\n（说明：用户上传的图片解析失败，无法查看图片；"
                    + "请基于文字描述回答，并提醒用户补充图片中的关键信息。）";
            reply = callLlmChat(textOnly, null, knowledgeContext, false);
        }
        return reply;
    }

    private String callLlmChat(String message, MultipartFile image, String knowledgeContext, boolean useVision) {
        String model = useVision ? llmVisionModel.trim() : llmModel.trim();
        try {
            HttpHeaders headers = new HttpHeaders();
            headers.setContentType(MediaType.APPLICATION_JSON);
            headers.setBearerAuth(llmApiKey);

            List<Map<String, Object>> messages = new ArrayList<>();
            messages.add(Map.of("role", "system", "content", buildLlmSystemPrompt(knowledgeContext)));
            messages.add(Map.of("role", "user", "content", buildLlmUserContent(message, image)));

            Map<String, Object> body = new LinkedHashMap<>();
            body.put("model", model);
            body.put("messages", messages);
            body.put("stream", false);
            if ("disabled".equalsIgnoreCase(StringUtils.trimAllWhitespace(llmThinking))) {
                body.put("thinking", Map.of("type", "disabled"));
            }
            if (!Double.isNaN(llmTemperature) && llmTemperature >= 0) {
                body.put("temperature", Math.min(llmTemperature, 2.0));
            }
            if (llmMaxTokens > 0) {
                body.put("max_tokens", llmMaxTokens);
            }

            log.debug("LLM request: model={}, useVision={}, knowledgeContextLength={}",
                    model, useVision, knowledgeContext == null ? 0 : knowledgeContext.length());

            String response = llmRestTemplate.postForObject(
                    llmApiUrl,
                    new HttpEntity<>(body, headers),
                    String.class
            );
            String reply = parseLlmReply(response);
            if (!StringUtils.hasText(reply)) {
                log.error("LLM returned empty content, model={}", model);
            }
            return reply;
        } catch (HttpStatusCodeException ex) {
            log.error("LLM request failed: model={}, status={}, body={}",
                    model, ex.getStatusCode(), abbreviate(ex.getResponseBodyAsString(), 500));
            return null;
        } catch (RestClientException ex) {
            log.error("LLM request failed: model={}, error={}", model, ex.getMessage());
            return null;
        } catch (Exception ex) {
            log.error("LLM request exception: model={}, error={}", model, ex.getMessage(), ex);
            return null;
        }
    }

    private String buildLlmSystemPrompt(String knowledgeContext) {
        String context = StringUtils.hasText(knowledgeContext)
                ? knowledgeContext
                : "（本次未从知识库检索到相关资料，请结合可靠的户外安全常识谨慎回答，并提醒用户知识库暂未收录相关内容。）";
        return LLM_SYSTEM_PROMPT + "\n【知识库参考资料】\n" + context;
    }

    private Object buildLlmUserContent(String message, MultipartFile image) throws IOException {
        if (image == null || image.isEmpty()) {
            return message;
        }
        String mediaType = resolveImageMediaType(image);
        String dataUrl = "data:" + mediaType + ";base64,"
                + Base64.getEncoder().encodeToString(image.getBytes());
        List<Map<String, Object>> parts = new ArrayList<>();
        parts.add(Map.of("type", "text", "text", message));
        parts.add(Map.of("type", "image_url", "image_url", Map.of("url", dataUrl)));
        return parts;
    }

    private String resolveImageMediaType(MultipartFile image) {
        String contentType = image.getContentType();
        if (StringUtils.hasText(contentType)) {
            String normalized = contentType.toLowerCase(Locale.ROOT);
            if ("image/jpeg".equals(normalized) || "image/jpg".equals(normalized)) {
                return "image/jpeg";
            }
            if ("image/png".equals(normalized) || "image/webp".equals(normalized) || "image/gif".equals(normalized)) {
                return normalized;
            }
        }
        String filename = image.getOriginalFilename();
        if (StringUtils.hasText(filename)) {
            String lower = filename.toLowerCase(Locale.ROOT);
            if (lower.endsWith(".png")) {
                return "image/png";
            }
            if (lower.endsWith(".webp")) {
                return "image/webp";
            }
            if (lower.endsWith(".gif")) {
                return "image/gif";
            }
        }
        return "image/jpeg";
    }

    private String parseLlmReply(String response) throws Exception {
        if (!StringUtils.hasText(response)) {
            return null;
        }
        JsonNode root = objectMapper.readTree(response);
        JsonNode choices = root.path("choices");
        if (!choices.isArray() || choices.isEmpty()) {
            JsonNode error = root.path("error");
            log.error("LLM response has no choices: code={}, message={}",
                    root.path("code").asText(error.path("code").asText("")),
                    abbreviate(root.path("message").asText(error.path("message").asText("")), 300));
            return null;
        }
        JsonNode content = choices.get(0).path("message").path("content");
        if (content.isTextual()) {
            String text = cleanLlmReply(content.asText());
            if (StringUtils.hasText(text)) {
                return text;
            }
        }
        if (content.isArray()) {
            StringBuilder sb = new StringBuilder();
            for (JsonNode part : content) {
                if (part.has("text")) {
                    sb.append(part.path("text").asText(""));
                } else if (part.has("content")) {
                    sb.append(part.path("content").asText(""));
                }
            }
            String text = cleanLlmReply(sb.toString());
            if (StringUtils.hasText(text)) {
                return text;
            }
        }
        return null;
    }

    private String cleanLlmReply(String text) {
        if (!StringUtils.hasText(text)) {
            return "";
        }
        // 去掉推理模型可能输出的思考段（U+003C 为尖括号，避免正则中出现裸标签）
        String cleaned = text.replaceAll("(?s)\\u003cthink\\u003e.*?\\u003c/think\\u003e", "").trim();
        // 去掉模型偶尔包裹整段回复的 ```markdown ... ```
        if (cleaned.startsWith("```") && cleaned.endsWith("```") && cleaned.length() > 6) {
            int firstLineEnd = cleaned.indexOf('\n');
            if (firstLineEnd > 0) {
                String inner = cleaned.substring(firstLineEnd + 1, cleaned.length() - 3).trim();
                if (StringUtils.hasText(inner)) {
                    cleaned = inner;
                }
            }
        }
        return cleaned;
    }

    private boolean shouldSuggestHelp(String message) {
        return containsAny(message, "求助", "救命", "受伤", "危险", "迷路",
                "扭伤", "崴脚", "找不到路", "大量出血", "呼吸困难", "意识不清", "胸痛");
    }

    private static String abbreviate(String text, int maxLength) {
        if (!StringUtils.hasText(text)) {
            return "";
        }
        String oneLine = text.replaceAll("\\s+", " ").trim();
        return oneLine.length() <= maxLength ? oneLine : oneLine.substring(0, maxLength) + "...";
    }

    /* ======================== Dify 兜底 ======================== */

    private String requestDify(Long userId, String message, MultipartFile image, String knowledgeContext) {
        try {
            HttpHeaders headers = new HttpHeaders();
            headers.setContentType(MediaType.APPLICATION_JSON);
            headers.setBearerAuth(difyApiKey);

            String user = difyUserPrefix + userId;
            Map<String, Object> body = new HashMap<>();
            body.put("inputs", Map.of());
            body.put("query", buildDifyQuery(message, knowledgeContext));
            body.put("response_mode", "blocking");
            body.put("conversation_id", "");
            body.put("user", user);

            String uploadFileId = uploadImageToDify(user, image);
            if (StringUtils.hasText(uploadFileId)) {
                body.put("files", List.of(Map.of(
                        "type", "image",
                        "transfer_method", "local_file",
                        "upload_file_id", uploadFileId
                )));
            }

            String response = restTemplate.postForObject(
                    difyApiUrl,
                    new HttpEntity<>(body, headers),
                    String.class
            );
            return parseDifyReply(response);
        } catch (RestClientException ex) {
            log.error("Dify request failed: {}", ex.getMessage(), ex);
            return null;
        } catch (Exception ex) {
            log.error("Dify request exception: {}", ex.getMessage(), ex);
            return null;
        }
    }

    /**
     * 把检索到的知识库资料拼进 Dify 的 query 文本，无需在 Dify 侧配置输入变量。
     */
    private String buildDifyQuery(String message, String knowledgeContext) {
        if (!StringUtils.hasText(knowledgeContext)) {
            return message;
        }
        return "以下是从户外知识库检索到的参考资料，请优先依据这些资料回答用户问题；"
                + "如果资料与问题无关或不足以回答，请结合常识作答并说明资料中没有相关内容，不要编造：\n"
                + knowledgeContext
                + "\n\n用户问题：" + message;
    }

    private String uploadImageToDify(String user, MultipartFile image) throws IOException {
        if (image == null || image.isEmpty()) {
            return null;
        }
        if (!StringUtils.hasText(difyFileUploadUrl)) {
            return null;
        }

        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.MULTIPART_FORM_DATA);
        headers.setBearerAuth(difyApiKey);

        ByteArrayResource imageResource = new ByteArrayResource(image.getBytes()) {
            @Override
            public String getFilename() {
                return StringUtils.hasText(image.getOriginalFilename())
                        ? image.getOriginalFilename()
                        : "agent-image.jpg";
            }
        };

        HttpHeaders fileHeaders = new HttpHeaders();
        fileHeaders.setContentType(MediaType.parseMediaType(
                StringUtils.hasText(image.getContentType()) ? image.getContentType() : MediaType.IMAGE_JPEG_VALUE
        ));

        MultiValueMap<String, Object> body = new LinkedMultiValueMap<>();
        body.add("user", user);
        body.add("file", new HttpEntity<>(imageResource, fileHeaders));

        String response = restTemplate.postForObject(
                difyFileUploadUrl,
                new HttpEntity<>(body, headers),
                String.class
        );
        if (!StringUtils.hasText(response)) {
            return null;
        }

        JsonNode root = objectMapper.readTree(response);
        JsonNode id = root.get("id");
        return id == null ? null : id.asText();
    }

    private String parseDifyReply(String response) throws Exception {
        if (!StringUtils.hasText(response)) {
            return null;
        }
        JsonNode root = objectMapper.readTree(response);
        JsonNode answer = root.get("answer");
        if (answer != null && StringUtils.hasText(answer.asText())) {
            return answer.asText();
        }

        JsonNode outputs = root.path("data").path("outputs");
        if (outputs.isObject()) {
            for (String field : new String[]{"answer", "text", "result", "output", "reply"}) {
                JsonNode value = outputs.get(field);
                if (value != null && StringUtils.hasText(value.asText())) {
                    return value.asText();
                }
            }
        }
        return null;
    }

    /* ======================== 本地降级 ======================== */

    private AgentChatVO fallbackReply(String message, String knowledgeContext) {
        AgentChatVO vo = new AgentChatVO();
        String advice;
        if (containsAny(message, "大量出血", "呼吸困难", "意识不清", "胸痛")) {
            advice = "这可能是紧急情况。请立即拨打急救电话，并尽快发起求助；如果有大量出血，先持续加压止血。";
            vo.setSuggestHelp(true);
        } else if (containsAny(message, "扭伤", "崴脚")) {
            advice = "先停止活动，抬高患肢，尽快冷敷，每次约 15-20 分钟；如果不能负重、明显变形或疼痛很重，建议尽快求助。";
            vo.setSuggestHelp(true);
        } else if (containsAny(message, "迷路", "找不到路")) {
            advice = "先停在安全位置，保存体力和电量，查看是否能回到已知路线；如果天色变暗、受伤或无法判断方向，建议立即发起求助。";
            vo.setSuggestHelp(true);
        } else {
            advice = "我可以帮助你判断风险、给出基础应急建议，或协助发起求助。请告诉我你现在遇到了什么情况。";
            vo.setSuggestHelp(false);
        }
        // 大模型与 Dify 都不可用时，如果知识库有命中，直接把检索到的资料作为参考返回
        if (StringUtils.hasText(knowledgeContext)) {
            vo.setReply("以下是从户外知识库中检索到的参考资料：\n" + knowledgeContext + "\n\n" + advice);
        } else {
            vo.setReply(advice);
        }
        return vo;
    }

    private boolean containsAny(String text, String... keywords) {
        for (String keyword : keywords) {
            if (text.contains(keyword)) {
                return true;
            }
        }
        return false;
    }
}
