package org.wl.outdoor.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestTemplate;
import org.wl.outdoor.config.KnowledgeProperties;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

@Component
@RequiredArgsConstructor
public class EmbeddingClient {

    private final KnowledgeProperties properties;
    private final ObjectMapper objectMapper;

    // 必须设置超时：检索在 Agent 对话链路里同步调用，接口卡住时要尽快失败并降级
    private final RestTemplate restTemplate = createRestTemplate();

    private static RestTemplate createRestTemplate() {
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(5000);
        factory.setReadTimeout(30000);
        return new RestTemplate(factory);
    }

    public List<float[]> embed(List<String> texts) {
        KnowledgeProperties.Embedding cfg = properties.getEmbedding();
        if (!StringUtils.hasText(cfg.getApiUrl()) || !StringUtils.hasText(cfg.getApiKey())) {
            throw new IllegalStateException("embedding api-url / api-key 未配置");
        }
        int batch = Math.max(1, cfg.getBatchSize());
        List<float[]> result = new ArrayList<>();
        for (int i = 0; i < texts.size(); i += batch) {
            List<String> sub = texts.subList(i, Math.min(i + batch, texts.size()));
            result.addAll(embedBatch(sub));
        }
        return result;
    }

    public float[] embedOne(String text) {
        return embed(List.of(text)).get(0);
    }

    private List<float[]> embedBatch(List<String> texts) {
        KnowledgeProperties.Embedding cfg = properties.getEmbedding();
        int expectedDim = properties.getMilvus().getDimension();

        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        headers.setBearerAuth(cfg.getApiKey());

        Map<String, Object> body = new HashMap<>();
        body.put("model", cfg.getModel());
        body.put("input", texts);

        String response;
        try {
            response = restTemplate.postForObject(cfg.getApiUrl(), new HttpEntity<>(body, headers), String.class);
        } catch (RestClientException e) {
            throw new IllegalStateException("调用 embedding 接口失败: " + e.getMessage(), e);
        }

        try {
            JsonNode data = objectMapper.readTree(response).path("data");
            if (!data.isArray() || data.size() != texts.size()) {
                throw new IllegalStateException("embedding 返回条数不匹配: " + response);
            }
            List<JsonNode> items = new ArrayList<>();
            data.forEach(items::add);
            items.sort(Comparator.comparingInt(n -> n.path("index").asInt()));

            List<float[]> vectors = new ArrayList<>(items.size());
            for (JsonNode item : items) {
                JsonNode emb = item.path("embedding");
                if (emb.size() != expectedDim) {
                    throw new IllegalStateException("embedding 维度=" + emb.size()
                            + "，与 knowledge.milvus.dimension=" + expectedDim + " 不一致");
                }
                float[] v = new float[emb.size()];
                for (int j = 0; j < v.length; j++) {
                    v[j] = (float) emb.get(j).asDouble();
                }
                vectors.add(v);
            }
            return vectors;
        } catch (IllegalStateException e) {
            throw e;
        } catch (Exception e) {
            throw new IllegalStateException("解析 embedding 响应失败: " + e.getMessage(), e);
        }
    }
}
