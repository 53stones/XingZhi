CREATE TABLE IF NOT EXISTS `help_conversation` (
  `id` bigint NOT NULL AUTO_INCREMENT COMMENT '对话ID',
  `help_id` bigint NOT NULL COMMENT '求助事件ID',
  `requester_id` bigint NOT NULL COMMENT '求助人用户ID',
  `responder_id` bigint NOT NULL COMMENT '响应人用户ID',
  `requester_deleted` tinyint NOT NULL DEFAULT '0' COMMENT '求助人是否删除该对话：0否 1是（仅对自己隐藏）',
  `responder_deleted` tinyint NOT NULL DEFAULT '0' COMMENT '响应人是否删除该对话：0否 1是（仅对自己隐藏）',
  `last_message` varchar(500) DEFAULT NULL COMMENT '最后一条消息摘要',
  `last_message_time` datetime DEFAULT NULL COMMENT '最后消息时间',
  `create_time` datetime DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `update_time` datetime DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_help_responder` (`help_id`, `responder_id`),
  KEY `idx_requester_id` (`requester_id`),
  KEY `idx_responder_id` (`responder_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='互助对话';

CREATE TABLE IF NOT EXISTS `help_message` (
  `id` bigint NOT NULL AUTO_INCREMENT COMMENT '消息ID',
  `conversation_id` bigint NOT NULL COMMENT '对话ID',
  `sender_id` bigint NOT NULL COMMENT '发送人用户ID',
  `receiver_id` bigint NOT NULL COMMENT '接收人用户ID',
  `content` varchar(1000) NOT NULL COMMENT '消息内容（图片消息为图片说明，可为空字符串）',
  `image_url` varchar(500) DEFAULT NULL COMMENT '图片地址（相对路径 /uploads/chat/...），文本消息为空',
  `read_flag` tinyint NOT NULL DEFAULT '0' COMMENT '已读状态：0未读 1已读',
  `create_time` datetime DEFAULT CURRENT_TIMESTAMP COMMENT '发送时间',
  PRIMARY KEY (`id`),
  KEY `idx_conversation_id` (`conversation_id`, `id`),
  KEY `idx_receiver_read` (`receiver_id`, `read_flag`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci COMMENT='互助消息';
