package org.wl.outdoor.service;

import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.util.StringUtils;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.UUID;

/**
 * 头像、互助对话图片等媒体文件存储（保存在工作目录 uploads/ 下，通过 /uploads/** 静态访问）。
 */
@Slf4j
@Service
public class MediaStorageService {
    private static final long MAX_AVATAR_BYTES = 5 * 1024 * 1024L;
    private static final long MAX_CHAT_IMAGE_BYTES = 10 * 1024 * 1024L;
    private static final String AVATAR_DIR = "avatars";
    private static final String CHAT_DIR = "chat";

    private final Path uploadRoot = Paths.get("uploads").toAbsolutePath().normalize();

    public String saveAvatar(Long userId, MultipartFile file) {
        return saveImage(file, AVATAR_DIR, "u" + userId, MAX_AVATAR_BYTES);
    }

    public String saveChatImage(Long conversationId, MultipartFile file) {
        return saveImage(file, CHAT_DIR, "c" + conversationId, MAX_CHAT_IMAGE_BYTES);
    }

    private String saveImage(MultipartFile file, String subDir, String prefix, long maxBytes) {
        if (file == null || file.isEmpty()) {
            throw new RuntimeException("请选择要上传的图片");
        }
        if (file.getSize() > maxBytes) {
            throw new RuntimeException("图片不能超过 " + (maxBytes / 1024 / 1024) + "MB");
        }
        try {
            byte[] bytes = file.getBytes();
            String ext = detectImageExtension(bytes);
            if (ext == null) {
                throw new RuntimeException("仅支持 JPG / PNG / WebP 格式的图片");
            }
            Path dir = uploadRoot.resolve(subDir).normalize();
            Files.createDirectories(dir);
            String filename = prefix + "_" + System.currentTimeMillis() + "_" + UUID.randomUUID().toString().substring(0, 8) + "." + ext;
            Files.write(dir.resolve(filename), bytes);
            return "/uploads/" + subDir + "/" + filename;
        } catch (IOException e) {
            throw new RuntimeException("保存图片失败: " + e.getMessage(), e);
        }
    }

    /**
     * 删除旧头像文件（只允许删除 uploads/avatars 下由本服务生成的文件）。
     */
    public void deleteAvatarIfOwned(String avatarUrl) {
        if (!StringUtils.hasText(avatarUrl) || !avatarUrl.startsWith("/uploads/" + AVATAR_DIR + "/")) {
            return;
        }
        String filename = avatarUrl.substring(("/uploads/" + AVATAR_DIR + "/").length());
        if (!StringUtils.hasText(filename) || filename.contains("/") || filename.contains("\\") || filename.contains("..")) {
            return;
        }
        try {
            Files.deleteIfExists(uploadRoot.resolve(AVATAR_DIR).resolve(filename));
        } catch (IOException e) {
            log.warn("删除旧头像失败: {}", e.getMessage());
        }
    }

    private String detectImageExtension(byte[] bytes) {
        if (bytes == null || bytes.length < 12) {
            return null;
        }
        // JPEG: FF D8 FF
        if ((bytes[0] & 0xFF) == 0xFF && (bytes[1] & 0xFF) == 0xD8 && (bytes[2] & 0xFF) == 0xFF) {
            return "jpg";
        }
        // PNG: 89 50 4E 47 0D 0A 1A 0A
        if ((bytes[0] & 0xFF) == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) {
            return "png";
        }
        // WebP: RIFF....WEBP
        if (bytes[0] == 'R' && bytes[1] == 'I' && bytes[2] == 'F' && bytes[3] == 'F'
                && bytes[8] == 'W' && bytes[9] == 'E' && bytes[10] == 'B' && bytes[11] == 'P') {
            return "webp";
        }
        return null;
    }
}
