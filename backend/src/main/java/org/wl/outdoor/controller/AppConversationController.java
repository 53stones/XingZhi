package org.wl.outdoor.controller;

import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RequestPart;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;
import org.wl.outdoor.common.LoginUserContext;
import org.wl.outdoor.common.Result;
import org.wl.outdoor.dto.SendMessageDTO;
import org.wl.outdoor.service.ConversationService;
import org.wl.outdoor.vo.ChatMessageVO;
import org.wl.outdoor.vo.ConversationVO;

import java.util.List;

@RestController
@RequestMapping("/app/conversations")
public class AppConversationController {
    private final ConversationService conversationService;

    public AppConversationController(ConversationService conversationService) {
        this.conversationService = conversationService;
    }

    @GetMapping
    public Result<List<ConversationVO>> list() {
        return Result.success(conversationService.listMine(LoginUserContext.getUserId()));
    }

    @PostMapping("/help/{helpId}")
    public Result<ConversationVO> openByHelp(@PathVariable Long helpId) {
        return Result.success(conversationService.getOrCreateByHelp(LoginUserContext.getUserId(), helpId));
    }

    @GetMapping("/{id}/messages")
    public Result<List<ChatMessageVO>> messages(
            @PathVariable Long id,
            @RequestParam(required = false) Long afterId
    ) {
        return Result.success(conversationService.listMessages(LoginUserContext.getUserId(), id, afterId));
    }

    @PostMapping("/{id}/messages")
    public Result<ChatMessageVO> send(@PathVariable Long id, @RequestBody SendMessageDTO dto) {
        return Result.success(conversationService.sendMessage(
                LoginUserContext.getUserId(),
                id,
                dto == null ? null : dto.getContent()
        ));
    }

    /**
     * 发送图片消息（可选附带文字说明）。
     */
    @PostMapping(value = "/{id}/images", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public Result<ChatMessageVO> sendImage(
            @PathVariable Long id,
            @RequestParam(required = false) String content,
            @RequestPart("image") MultipartFile image
    ) {
        return Result.success(conversationService.sendImageMessage(
                LoginUserContext.getUserId(),
                id,
                image,
                content
        ));
    }

    /**
     * 删除对话：仅从当前用户的消息列表中移除（对方不受影响）。
     */
    @DeleteMapping("/{id}")
    public Result<Void> delete(@PathVariable Long id) {
        conversationService.deleteConversation(LoginUserContext.getUserId(), id);
        return Result.success();
    }
}
