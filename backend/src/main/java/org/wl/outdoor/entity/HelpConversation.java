package org.wl.outdoor.entity;

import com.baomidou.mybatisplus.annotation.TableName;
import lombok.Data;

import java.time.LocalDateTime;

@Data
@TableName("help_conversation")
public class HelpConversation {
    private Long id;

    private Long helpId;

    private Long requesterId;

    private Long responderId;

    /** 0 否 1 是：仅对求助人隐藏该对话 */
    private Integer requesterDeleted;

    /** 0 否 1 是：仅对响应人隐藏该对话 */
    private Integer responderDeleted;

    private String lastMessage;

    private LocalDateTime lastMessageTime;

    private LocalDateTime createTime;

    private LocalDateTime updateTime;
}
