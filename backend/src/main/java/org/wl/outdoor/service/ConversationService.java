package org.wl.outdoor.service;

import org.springframework.web.multipart.MultipartFile;
import org.wl.outdoor.entity.HelpConversation;
import org.wl.outdoor.vo.ChatMessageVO;
import org.wl.outdoor.vo.ConversationVO;

import java.util.List;

public interface ConversationService {
    HelpConversation ensureConversation(Long helpId, Long requesterId, Long responderId);

    ConversationVO getOrCreateByHelp(Long userId, Long helpId);

    List<ConversationVO> listMine(Long userId);

    List<ChatMessageVO> listMessages(Long userId, Long conversationId, Long afterId);

    ChatMessageVO sendMessage(Long userId, Long conversationId, String content);

    ChatMessageVO sendImageMessage(Long userId, Long conversationId, MultipartFile image, String content);

    void deleteConversation(Long userId, Long conversationId);
}
