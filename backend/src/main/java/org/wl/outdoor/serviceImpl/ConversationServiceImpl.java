package org.wl.outdoor.serviceImpl;

import com.baomidou.mybatisplus.core.conditions.query.LambdaQueryWrapper;
import com.baomidou.mybatisplus.core.conditions.update.LambdaUpdateWrapper;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.util.StringUtils;
import org.wl.outdoor.entity.AppUser;
import org.wl.outdoor.entity.HelpConversation;
import org.wl.outdoor.entity.HelpEvent;
import org.wl.outdoor.entity.HelpMessage;
import org.wl.outdoor.mapper.AppUserMapper;
import org.wl.outdoor.mapper.HelpConversationMapper;
import org.wl.outdoor.mapper.HelpEventMapper;
import org.wl.outdoor.mapper.HelpMessageMapper;
import org.wl.outdoor.service.ConversationService;
import org.wl.outdoor.service.MediaStorageService;
import org.wl.outdoor.vo.ChatMessageVO;
import org.wl.outdoor.vo.ConversationVO;
import org.springframework.web.multipart.MultipartFile;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

@Service
public class ConversationServiceImpl implements ConversationService {
    private final HelpConversationMapper helpConversationMapper;
    private final HelpMessageMapper helpMessageMapper;
    private final HelpEventMapper helpEventMapper;
    private final AppUserMapper appUserMapper;
    private final MediaStorageService mediaStorageService;

    public ConversationServiceImpl(
            HelpConversationMapper helpConversationMapper,
            HelpMessageMapper helpMessageMapper,
            HelpEventMapper helpEventMapper,
            AppUserMapper appUserMapper,
            MediaStorageService mediaStorageService
    ) {
        this.helpConversationMapper = helpConversationMapper;
        this.helpMessageMapper = helpMessageMapper;
        this.helpEventMapper = helpEventMapper;
        this.appUserMapper = appUserMapper;
        this.mediaStorageService = mediaStorageService;
    }

    @Override
    @Transactional
    public HelpConversation ensureConversation(Long helpId, Long requesterId, Long responderId) {
        HelpConversation existing = findConversation(helpId, responderId);
        if (existing != null) {
            return existing;
        }
        HelpConversation conversation = new HelpConversation();
        conversation.setHelpId(helpId);
        conversation.setRequesterId(requesterId);
        conversation.setResponderId(responderId);
        conversation.setRequesterDeleted(0);
        conversation.setResponderDeleted(0);
        conversation.setCreateTime(LocalDateTime.now());
        conversation.setUpdateTime(LocalDateTime.now());
        try {
            helpConversationMapper.insert(conversation);
            return conversation;
        } catch (DuplicateKeyException e) {
            HelpConversation concurrent = findConversation(helpId, responderId);
            if (concurrent != null) {
                return concurrent;
            }
            throw e;
        }
    }

    @Override
    public ConversationVO getOrCreateByHelp(Long userId, Long helpId) {
        HelpEvent event = helpEventMapper.selectById(helpId);
        if (event == null) {
            throw new RuntimeException("求助事件不存在");
        }
        if (userId.equals(event.getRequesterId())) {
            HelpConversation conversation = helpConversationMapper.selectOne(
                    new LambdaQueryWrapper<HelpConversation>()
                            .eq(HelpConversation::getHelpId, helpId)
                            .eq(HelpConversation::getRequesterDeleted, 0)
                            .orderByDesc(HelpConversation::getId)
                            .last("limit 1")
            );
            if (conversation == null) {
                throw new RuntimeException("还没有人响应这条求助，暂时无法对话");
            }
            return toVO(conversation, userId);
        }
        if (userId.equals(event.getResponderId())) {
            HelpConversation conversation = ensureConversation(helpId, event.getRequesterId(), userId);
            return toVO(conversation, userId);
        }
        throw new RuntimeException("无权访问该求助的对话");
    }

    @Override
    public List<ConversationVO> listMine(Long userId) {
        List<HelpConversation> conversations = helpConversationMapper.selectList(
                new LambdaQueryWrapper<HelpConversation>()
                        .and(wrapper -> wrapper
                                .nested(w -> w.eq(HelpConversation::getRequesterId, userId)
                                        .eq(HelpConversation::getRequesterDeleted, 0))
                                .or(w -> w.eq(HelpConversation::getResponderId, userId)
                                        .eq(HelpConversation::getResponderDeleted, 0)))
                        .orderByDesc(HelpConversation::getLastMessageTime)
                        .orderByDesc(HelpConversation::getCreateTime)
                        .last("limit 100")
        );
        List<ConversationVO> result = new ArrayList<>(conversations.size());
        for (HelpConversation conversation : conversations) {
            result.add(toVO(conversation, userId));
        }
        return result;
    }

    @Override
    @Transactional
    public List<ChatMessageVO> listMessages(Long userId, Long conversationId, Long afterId) {
        requireParticipant(userId, conversationId);

        List<HelpMessage> messages;
        if (afterId != null) {
            messages = helpMessageMapper.selectList(
                    new LambdaQueryWrapper<HelpMessage>()
                            .eq(HelpMessage::getConversationId, conversationId)
                            .gt(HelpMessage::getId, afterId)
                            .orderByAsc(HelpMessage::getId)
                            .last("limit 200")
            );
        } else {
            messages = helpMessageMapper.selectList(
                    new LambdaQueryWrapper<HelpMessage>()
                            .eq(HelpMessage::getConversationId, conversationId)
                            .orderByDesc(HelpMessage::getId)
                            .last("limit 200")
            );
            Collections.reverse(messages);
        }

        // 拉取消息即视为已读对方发来的消息
        helpMessageMapper.update(
                null,
                new LambdaUpdateWrapper<HelpMessage>()
                        .eq(HelpMessage::getConversationId, conversationId)
                        .eq(HelpMessage::getReceiverId, userId)
                        .eq(HelpMessage::getReadFlag, 0)
                        .set(HelpMessage::getReadFlag, 1)
        );

        List<ChatMessageVO> result = new ArrayList<>(messages.size());
        for (HelpMessage message : messages) {
            boolean mine = userId.equals(message.getSenderId());
            ChatMessageVO vo = toMessageVO(message, userId);
            if (!mine) {
                vo.setReadFlag(1);
            }
            result.add(vo);
        }
        return result;
    }

    @Override
    @Transactional
    public ChatMessageVO sendMessage(Long userId, Long conversationId, String content) {
        HelpConversation conversation = requireParticipant(userId, conversationId);
        if (!StringUtils.hasText(content)) {
            throw new RuntimeException("消息内容不能为空");
        }
        String text = content.trim();
        if (text.length() > 1000) {
            throw new RuntimeException("消息内容不能超过 1000 字");
        }
        Long receiverId = userId.equals(conversation.getRequesterId())
                ? conversation.getResponderId()
                : conversation.getRequesterId();

        LocalDateTime now = LocalDateTime.now();
        HelpMessage message = new HelpMessage();
        message.setConversationId(conversationId);
        message.setSenderId(userId);
        message.setReceiverId(receiverId);
        message.setContent(text);
        message.setReadFlag(0);
        message.setCreateTime(now);
        helpMessageMapper.insert(message);

        conversation.setLastMessage(text.length() > 200 ? text.substring(0, 200) + "..." : text);
        conversation.setLastMessageTime(now);
        // 任意一方发来新消息时，让已删除该对话的一方也重新看到会话
        conversation.setRequesterDeleted(0);
        conversation.setResponderDeleted(0);
        conversation.setUpdateTime(now);
        helpConversationMapper.updateById(conversation);

        return toMessageVO(message, userId);
    }

    @Override
    @Transactional
    public ChatMessageVO sendImageMessage(Long userId, Long conversationId, MultipartFile image, String content) {
        HelpConversation conversation = requireParticipant(userId, conversationId);
        String caption = content == null ? "" : content.trim();
        if (caption.length() > 1000) {
            throw new RuntimeException("图片说明不能超过 1000 字");
        }
        String imageUrl = mediaStorageService.saveChatImage(conversationId, image);
        Long receiverId = userId.equals(conversation.getRequesterId())
                ? conversation.getResponderId()
                : conversation.getRequesterId();

        LocalDateTime now = LocalDateTime.now();
        HelpMessage message = new HelpMessage();
        message.setConversationId(conversationId);
        message.setSenderId(userId);
        message.setReceiverId(receiverId);
        message.setContent(caption);
        message.setImageUrl(imageUrl);
        message.setReadFlag(0);
        message.setCreateTime(now);
        helpMessageMapper.insert(message);

        String preview = StringUtils.hasText(caption) ? "[图片] " + caption : "[图片]";
        conversation.setLastMessage(preview.length() > 200 ? preview.substring(0, 200) + "..." : preview);
        conversation.setLastMessageTime(now);
        conversation.setRequesterDeleted(0);
        conversation.setResponderDeleted(0);
        conversation.setUpdateTime(now);
        helpConversationMapper.updateById(conversation);

        return toMessageVO(message, userId);
    }

    @Override
    public void deleteConversation(Long userId, Long conversationId) {
        HelpConversation conversation = requireParticipant(userId, conversationId);
        if (userId.equals(conversation.getRequesterId())) {
            conversation.setRequesterDeleted(1);
        } else {
            conversation.setResponderDeleted(1);
        }
        conversation.setUpdateTime(LocalDateTime.now());
        helpConversationMapper.updateById(conversation);
    }

    private HelpConversation findConversation(Long helpId, Long responderId) {
        return helpConversationMapper.selectOne(
                new LambdaQueryWrapper<HelpConversation>()
                        .eq(HelpConversation::getHelpId, helpId)
                        .eq(HelpConversation::getResponderId, responderId)
                        .last("limit 1")
        );
    }

    private HelpConversation requireParticipant(Long userId, Long conversationId) {
        HelpConversation conversation = helpConversationMapper.selectById(conversationId);
        if (conversation == null) {
            throw new RuntimeException("对话不存在");
        }
        if (!userId.equals(conversation.getRequesterId()) && !userId.equals(conversation.getResponderId())) {
            throw new RuntimeException("无权访问该对话");
        }
        return conversation;
    }

    private ConversationVO toVO(HelpConversation conversation, Long userId) {
        ConversationVO vo = new ConversationVO();
        vo.setId(conversation.getId());
        vo.setHelpId(conversation.getHelpId());
        vo.setRequesterId(conversation.getRequesterId());
        vo.setResponderId(conversation.getResponderId());
        vo.setLastMessage(conversation.getLastMessage());
        vo.setLastMessageTime(conversation.getLastMessageTime());
        vo.setCreateTime(conversation.getCreateTime());

        HelpEvent event = helpEventMapper.selectById(conversation.getHelpId());
        if (event != null) {
            vo.setHelpType(event.getHelpType());
            vo.setHelpStatus(event.getStatus());
            vo.setHelpStatusName(getStatusName(event.getStatus()));
        } else {
            vo.setHelpType("互助对话");
        }

        AppUser requester = appUserMapper.selectById(conversation.getRequesterId());
        AppUser responder = appUserMapper.selectById(conversation.getResponderId());
        vo.setRequesterName(displayName(requester));
        vo.setResponderName(displayName(responder));

        boolean isRequester = userId.equals(conversation.getRequesterId());
        AppUser other = isRequester ? responder : requester;
        Long otherUserId = isRequester ? conversation.getResponderId() : conversation.getRequesterId();
        vo.setOtherUserId(otherUserId);
        vo.setOtherName(displayName(other));
        vo.setOtherPhone(other == null ? null : other.getPhone());
        vo.setOtherAvatar(other == null ? null : other.getAvatar());

        Long unread = helpMessageMapper.selectCount(
                new LambdaQueryWrapper<HelpMessage>()
                        .eq(HelpMessage::getConversationId, conversation.getId())
                        .eq(HelpMessage::getReceiverId, userId)
                        .eq(HelpMessage::getReadFlag, 0)
        );
        vo.setUnreadCount(unread == null ? 0L : unread);
        return vo;
    }

    private ChatMessageVO toMessageVO(HelpMessage message, Long userId) {
        ChatMessageVO vo = new ChatMessageVO();
        vo.setId(message.getId());
        vo.setConversationId(message.getConversationId());
        vo.setSenderId(message.getSenderId());
        vo.setReceiverId(message.getReceiverId());
        vo.setContent(message.getContent());
        vo.setImageUrl(message.getImageUrl());
        vo.setReadFlag(message.getReadFlag());
        vo.setCreateTime(message.getCreateTime());
        vo.setMine(userId.equals(message.getSenderId()));
        return vo;
    }

    private String displayName(AppUser user) {
        if (user == null) {
            return "未知用户";
        }
        if (StringUtils.hasText(user.getNickname())) {
            return user.getNickname();
        }
        if (StringUtils.hasText(user.getUsername())) {
            return user.getUsername();
        }
        return "用户" + user.getId();
    }

    private String getStatusName(Integer status) {
        if (status == null) {
            return "未知";
        }
        return switch (status) {
            case 0 -> "待响应";
            case 1 -> "已响应";
            case 2 -> "进行中";
            case 3 -> "已完成";
            case 4 -> "已取消";
            default -> "未知";
        };
    }
}
