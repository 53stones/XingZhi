package org.wl.outdoor.vo;

import lombok.Data;

import java.time.LocalDateTime;

@Data
public class ConversationVO {
    private Long id;

    private Long helpId;

    private String helpType;

    private Integer helpStatus;

    private String helpStatusName;

    private Long requesterId;

    private String requesterName;

    private Long responderId;

    private String responderName;

    private Long otherUserId;

    private String otherName;

    private String otherPhone;

    private String otherAvatar;

    private String lastMessage;

    private LocalDateTime lastMessageTime;

    private Long unreadCount;

    private LocalDateTime createTime;
}
