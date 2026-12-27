package org.wl.outdoor.entity;

import com.baomidou.mybatisplus.annotation.TableName;
import lombok.Data;

import java.time.LocalDateTime;

@Data
@TableName("help_message")
public class HelpMessage {
    private Long id;

    private Long conversationId;

    private Long senderId;

    private Long receiverId;

    private String content;

    /** 图片消息的图片访问地址（相对路径 /uploads/chat/...），文本消息为空 */
    private String imageUrl;

    private Integer readFlag;

    private LocalDateTime createTime;
}
