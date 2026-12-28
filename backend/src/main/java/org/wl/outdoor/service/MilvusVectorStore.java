package org.wl.outdoor.service;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.google.gson.Gson;
import com.google.gson.JsonObject;
import io.milvus.common.clientenum.FunctionType;
import io.milvus.v2.client.MilvusClientV2;
import io.milvus.v2.common.DataType;
import io.milvus.v2.common.IndexParam;
import io.milvus.v2.service.collection.request.AddFieldReq;
import io.milvus.v2.service.collection.request.CreateCollectionReq;
import io.milvus.v2.service.collection.request.CreateCollectionReq.CollectionSchema;
import io.milvus.v2.service.collection.request.CreateCollectionReq.Function;
import io.milvus.v2.service.collection.request.HasCollectionReq;
import io.milvus.v2.service.utility.request.FlushReq;
import io.milvus.v2.service.vector.request.DeleteReq;
import io.milvus.v2.service.vector.request.InsertReq;
import jakarta.annotation.PostConstruct;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.util.StringUtils;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestTemplate;
import org.wl.outdoor.config.KnowledgeProperties;
import org.wl.outdoor.vo.KnowledgeHitVO;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@Slf4j
@Component
@RequiredArgsConstructor
public class MilvusVectorStore {

    private final MilvusClientV2 milvusClient;
    private final KnowledgeProperties properties;
    private final ObjectMapper objectMapper;

    /**
     * 仅用于混合检索的 REST 调用。
     * 说明：milvus-sdk-java 2.6.28 的 gRPC 全文检索在把查询文本转成字节时用的是 JVM 默认字符集
     * （中文 Windows 下是 GBK），Milvus 服务端要求 UTF-8，会报 "string data must be utf8 format"，
     * 且失败后会重试 75 次耗时数分钟，因此混合检索改走 Milvus REST 接口（JSON 天然 UTF-8）。
     */
    private final RestTemplate restTemplate = createRestTemplate();

    private static RestTemplate createRestTemplate() {
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(5000);
        factory.setReadTimeout(15000);
        return new RestTemplate(factory);
    }

    @PostConstruct
    public void init() {
        if (!properties.isEnabled()) {
            log.info("知识库未启用，跳过 Milvus 初始化");
            return;
        }
        try {
            ensureCollection();
        } catch (Exception e) {
            log.error("初始化 Milvus collection 失败: {}", e.getMessage(), e);
        }
    }

    private void ensureCollection() {
        String collection = properties.getMilvus().getCollection();
        Boolean exists = milvusClient.hasCollection(
                HasCollectionReq.builder().collectionName(collection).build());
        if (Boolean.TRUE.equals(exists)) {
            log.info("Milvus collection [{}] 已存在", collection);
            return;
        }

        CollectionSchema schema = CollectionSchema.builder().build();
        schema.addField(AddFieldReq.builder()
                .fieldName("chunk_id").dataType(DataType.VarChar)
                .maxLength(64).isPrimaryKey(true).autoID(false).build());
        schema.addField(AddFieldReq.builder()
                .fieldName("doc_id").dataType(DataType.Int64).build());
        schema.addField(AddFieldReq.builder()
                .fieldName("chunk_index").dataType(DataType.Int32).build());
        schema.addField(AddFieldReq.builder()
                .fieldName("title").dataType(DataType.VarChar).maxLength(512).build());
        schema.addField(AddFieldReq.builder()
                .fieldName("category").dataType(DataType.VarChar).maxLength(64).build());
        schema.addField(AddFieldReq.builder()
                .fieldName("content").dataType(DataType.VarChar).maxLength(8192)
                .enableAnalyzer(true)
                .analyzerParams(Map.of("type", "chinese"))
                .build());
        schema.addField(AddFieldReq.builder()
                .fieldName("dense_vector").dataType(DataType.FloatVector)
                .dimension(properties.getMilvus().getDimension()).build());
        schema.addField(AddFieldReq.builder()
                .fieldName("sparse_vector").dataType(DataType.SparseFloatVector).build());

        // 由 Milvus 自动把 content 转成 BM25 稀疏向量
        schema.addFunction(Function.builder()
                .functionType(FunctionType.BM25)
                .name("content_bm25")
                .inputFieldNames(List.of("content"))
                .outputFieldNames(List.of("sparse_vector"))
                .build());

        List<IndexParam> indexes = new ArrayList<>();
        indexes.add(IndexParam.builder()
                .fieldName("dense_vector")
                .indexType(IndexParam.IndexType.AUTOINDEX)
                .metricType(IndexParam.MetricType.COSINE)
                .build());
        indexes.add(IndexParam.builder()
                .fieldName("sparse_vector")
                .indexType(IndexParam.IndexType.SPARSE_INVERTED_INDEX)
                .metricType(IndexParam.MetricType.BM25)
                .build());
        indexes.add(IndexParam.builder()
                .fieldName("doc_id")
                .indexType(IndexParam.IndexType.INVERTED)
                .build());
        indexes.add(IndexParam.builder()
                .fieldName("category")
                .indexType(IndexParam.IndexType.INVERTED)
                .build());

        milvusClient.createCollection(CreateCollectionReq.builder()
                .collectionName(collection)
                .collectionSchema(schema)
                .indexParams(indexes)
                .build());
        log.info("Milvus collection [{}] 创建成功，dimension={}", collection,
                properties.getMilvus().getDimension());
    }

    public void insertChunks(Long docId, String title, String category,
                             List<String> chunks, List<float[]> embeddings) {
        if (chunks == null || chunks.isEmpty()) {
            return;
        }
        Gson gson = new Gson();
        List<JsonObject> rows = new ArrayList<>();
        for (int i = 0; i < chunks.size(); i++) {
            JsonObject row = new JsonObject();
            row.addProperty("chunk_id", docId + "_" + i);
            row.addProperty("doc_id", docId);
            row.addProperty("chunk_index", i);
            row.addProperty("title", title);
            row.addProperty("category", category == null ? "" : category);
            row.addProperty("content", chunks.get(i));
            row.add("dense_vector", gson.toJsonTree(embeddings.get(i)));
            // 注意：不写 sparse_vector，由 BM25 Function 自动生成
            rows.add(row);
        }
        String collection = properties.getMilvus().getCollection();
        milvusClient.insert(InsertReq.builder().collectionName(collection).data(rows).build());
        milvusClient.flush(FlushReq.builder().collectionNames(List.of(collection)).build());
    }

    public void deleteByDocId(Long docId) {
        String collection = properties.getMilvus().getCollection();
        milvusClient.delete(DeleteReq.builder()
                .collectionName(collection)
                .filter("doc_id == " + docId)
                .build());
        // 删除后立即 flush，让删除操作尽快对检索可见，避免刚删完还能搜到旧切片
        try {
            milvusClient.flush(FlushReq.builder().collectionNames(List.of(collection)).build());
        } catch (Exception e) {
            log.warn("删除后 flush Milvus 失败（不影响删除结果，稍后可见）: {}", e.getMessage());
        }
    }

    /**
     * 混合检索：dense 语义向量 + BM25 稀疏向量，结果由 RRF（默认）或 WeightedRanker 融合排序。
     * 走 Milvus REST 接口 /v2/vectordb/entities/hybrid_search。
     */
    public List<KnowledgeHitVO> hybridSearch(float[] queryVector, String queryText, String category,
                                             int topK, int candidateK, String ranker,
                                             float denseWeight, float sparseWeight) {
        String filter = "";
        if (StringUtils.hasText(category)) {
            filter = "category == \"" + escapeFilterValue(category.trim()) + "\"";
        }

        Map<String, Object> denseReq = new HashMap<>();
        denseReq.put("data", List.of(queryVector));
        denseReq.put("annsField", "dense_vector");
        denseReq.put("limit", candidateK);
        if (StringUtils.hasText(filter)) {
            denseReq.put("filter", filter);
        }

        // 用查询原文做 BM25 全文检索，服务端按 collection 的 BM25 Function 自动生成查询稀疏向量
        Map<String, Object> sparseReq = new HashMap<>();
        sparseReq.put("data", List.of(queryText));
        sparseReq.put("annsField", "sparse_vector");
        sparseReq.put("limit", candidateK);
        if (StringUtils.hasText(filter)) {
            sparseReq.put("filter", filter);
        }

        Map<String, Object> rerank = new HashMap<>();
        if ("weighted".equalsIgnoreCase(ranker)) {
            rerank.put("strategy", "weighted");
            rerank.put("params", Map.of("weights", List.of(denseWeight, sparseWeight)));
        } else {
            rerank.put("strategy", "rrf");
            rerank.put("params", Map.of("k", 60));
        }

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("collectionName", properties.getMilvus().getCollection());
        body.put("search", List.of(denseReq, sparseReq));
        body.put("rerank", rerank);
        body.put("limit", topK);
        body.put("outputFields", List.of("chunk_id", "doc_id", "chunk_index", "title", "category", "content"));

        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        if (StringUtils.hasText(properties.getMilvus().getToken())) {
            headers.setBearerAuth(properties.getMilvus().getToken());
        }

        String url = baseUri() + "/v2/vectordb/entities/hybrid_search";
        String response;
        try {
            response = restTemplate.postForObject(url, new HttpEntity<>(body, headers), String.class);
        } catch (RestClientException e) {
            throw new IllegalStateException("调用 Milvus 混合检索接口失败: " + e.getMessage(), e);
        }

        List<KnowledgeHitVO> hits = new ArrayList<>();
        try {
            JsonNode root = objectMapper.readTree(response);
            if (root == null || root.path("code").asInt(-1) != 0) {
                String message = root == null ? "空响应" : root.path("message").asText(String.valueOf(response));
                throw new IllegalStateException("Milvus 混合检索失败: " + message);
            }
            JsonNode data = root.path("data");
            if (!data.isArray()) {
                return hits;
            }
            Map<String, KnowledgeHitVO> dedup = new LinkedHashMap<>();
            for (JsonNode item : data) {
                KnowledgeHitVO hit = new KnowledgeHitVO();
                String chunkId = item.path("chunk_id").asText("");
                hit.setChunkId(chunkId);
                hit.setDocId(item.hasNonNull("doc_id") ? item.path("doc_id").asLong() : null);
                hit.setChunkIndex(item.hasNonNull("chunk_index") ? item.path("chunk_index").asInt() : null);
                hit.setTitle(item.path("title").asText(""));
                hit.setCategory(item.path("category").asText(""));
                hit.setContent(item.path("content").asText(""));
                if (item.hasNonNull("distance")) {
                    hit.setScore((float) item.path("distance").asDouble());
                } else if (item.hasNonNull("score")) {
                    hit.setScore((float) item.path("score").asDouble());
                }
                dedup.putIfAbsent(chunkId.isEmpty() ? "hit_" + dedup.size() : chunkId, hit);
            }
            hits.addAll(dedup.values());
            return hits;
        } catch (IllegalStateException e) {
            throw e;
        } catch (Exception e) {
            throw new IllegalStateException("解析 Milvus 混合检索响应失败: " + e.getMessage(), e);
        }
    }

    private String baseUri() {
        String uri = properties.getMilvus().getUri();
        if (!StringUtils.hasText(uri)) {
            uri = "http://localhost:19530";
        }
        uri = uri.trim();
        while (uri.endsWith("/")) {
            uri = uri.substring(0, uri.length() - 1);
        }
        return uri;
    }

    private static String escapeFilterValue(String value) {
        return value.replace("\\", "\\\\").replace("\"", "\\\"");
    }
}
