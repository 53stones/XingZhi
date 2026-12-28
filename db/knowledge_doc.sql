CREATE TABLE IF NOT EXISTS `knowledge_doc` (
                                               `id` BIGINT NOT NULL AUTO_INCREMENT COMMENT '文档ID',
                                               `title` VARCHAR(255) NOT NULL COMMENT '文档标题',
    `category` VARCHAR(64) DEFAULT '' COMMENT '分类：急救/装备/天气等',
    `file_name` VARCHAR(255) DEFAULT NULL COMMENT '原始文件名',
    `file_path` VARCHAR(512) DEFAULT NULL COMMENT '服务器保存路径',
    `file_size` BIGINT DEFAULT 0 COMMENT '文件大小(字节)',
    `chunk_count` INT DEFAULT 0 COMMENT '切片数量',
    `status` VARCHAR(16) NOT NULL DEFAULT 'PROCESSING' COMMENT 'PROCESSING/READY/FAILED',
    `error_msg` VARCHAR(512) DEFAULT NULL COMMENT '失败原因',
    `created_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    `updated_at` DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='知识库文档';