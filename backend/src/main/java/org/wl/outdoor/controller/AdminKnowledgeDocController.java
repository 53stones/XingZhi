package org.wl.outdoor.controller;

import lombok.RequiredArgsConstructor;
import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;
import org.wl.outdoor.common.Result;
import org.wl.outdoor.entity.KnowledgeDoc;
import org.wl.outdoor.service.KnowledgeDocService;
import org.wl.outdoor.service.KnowledgeRetrievalService;
import org.wl.outdoor.vo.KnowledgeHitVO;

import java.util.List;

@RestController
@RequestMapping("/admin/knowledge/docs")
@RequiredArgsConstructor
public class AdminKnowledgeDocController {

    private final KnowledgeDocService knowledgeDocService;
    private final KnowledgeRetrievalService knowledgeRetrievalService;

    @PostMapping(consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public Result<KnowledgeDoc> upload(@RequestParam("file") MultipartFile file,
                                       @RequestParam(required = false) String title,
                                       @RequestParam(required = false) String category) {
        return Result.success(knowledgeDocService.upload(file, title, category));
    }

    @GetMapping
    public Result<List<KnowledgeDoc>> list() {
        return Result.success(knowledgeDocService.list());
    }

    @DeleteMapping("/{id}")
    public Result<Void> delete(@PathVariable Long id) {
        knowledgeDocService.delete(id);
        return Result.success();
    }

    /**
     * 检索测试：GET /admin/knowledge/docs/search?query=扭伤怎么处理&category=急救
     */
    @GetMapping("/search")
    public Result<List<KnowledgeHitVO>> search(@RequestParam String query,
                                               @RequestParam(required = false) String category) {
        return Result.success(knowledgeRetrievalService.search(query, category));
    }
}
