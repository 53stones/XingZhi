package org.wl.outdoor.vo;

import lombok.Data;

@Data
public class KnowledgeHitVO {
    private String chunkId;
    private Long docId;
    private Integer chunkIndex;
    private String title;
    private String category;
    private String content;
    private Float score;
}
