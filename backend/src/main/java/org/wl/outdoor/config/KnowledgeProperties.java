package org.wl.outdoor.config;

import lombok.Data;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.stereotype.Component;

@Data
@Component
@ConfigurationProperties(prefix = "knowledge")
public class KnowledgeProperties {
    private boolean enabled = false;
    private String uploadDir = "uploads/knowledge";
    private Milvus milvus = new Milvus();
    private Embedding embedding = new Embedding();
    private Ocr ocr = new Ocr();
    private Chunk chunk = new Chunk();
    private Retrieval retrieval = new Retrieval();

    @Data
    public static class Milvus {
        private String uri = "http://localhost:19530";
        private String token = "";
        private String collection = "outdoor_knowledge";
        private int dimension = 1024;
    }

    @Data
    public static class Embedding {
        private String apiUrl = "";
        private String apiKey = "";
        private String model = "BAAI/bge-m3";
        private int batchSize = 16;
    }

    /**
     * 图片型 PDF / 图片文件的 OCR 配置（OpenAI 兼容的多模态接口，调用硅基流动 PaddleOCR-VL 等模型）
     */
    @Data
    public static class Ocr {
        private boolean enabled = true;
        private String apiUrl = "https://api.siliconflow.cn/v1/chat/completions";
        private String apiKey = "";
        private String model = "PaddlePaddle/PaddleOCR-VL-1.5";
        private int dpi = 150;
        private int maxPages = 30;
        private int minTextCharsPerPage = 30;
        private int timeoutSeconds = 120;
    }

    @Data
    public static class Chunk {
        private int size = 400;
        private int overlap = 80;
    }

    @Data
    public static class Retrieval {
        private int topK = 5;
        private int candidateK = 20;
        private String ranker = "rrf";
        private float denseWeight = 0.6f;
        private float sparseWeight = 0.4f;
    }
}