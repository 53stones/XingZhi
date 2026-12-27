package org.wl.outdoor.service;

import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;
import org.wl.outdoor.config.KnowledgeProperties;

import java.util.ArrayList;
import java.util.List;

@Component
@RequiredArgsConstructor
public class TextChunker {

    private final KnowledgeProperties properties;

    public List<String> split(String text) {
        int size = Math.max(100, properties.getChunk().getSize());
        int overlap = Math.max(0, Math.min(properties.getChunk().getOverlap(), size / 2));
        List<String> chunks = new ArrayList<>();
        if (text == null || text.isBlank()) {
            return chunks;
        }
        String normalized = text.replaceAll("\\n{2,}", "\n").trim();
        int len = normalized.length();
        int start = 0;
        while (start < len) {
            int end = Math.min(len, start + size);
            if (end < len) {
                int cut = lastBreak(normalized, start + size / 2, end);
                if (cut > 0) {
                    end = cut;
                }
            }
            String chunk = normalized.substring(start, end).trim();
            if (!chunk.isEmpty()) {
                chunks.add(chunk);
            }
            if (end >= len) {
                break;
            }
            start = Math.max(end - overlap, start + 1);
        }
        return chunks;
    }

    private int lastBreak(String s, int min, int max) {
        for (int i = max - 1; i >= min; i--) {
            char c = s.charAt(i);
            if (c == '。' || c == '！' || c == '？' || c == '\n'
                    || c == '.' || c == '!' || c == '?') {
                return i + 1;
            }
        }
        return -1;
    }
}
