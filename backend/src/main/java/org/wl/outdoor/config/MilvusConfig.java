package org.wl.outdoor.config;

import io.milvus.v2.client.ConnectConfig;
import io.milvus.v2.client.MilvusClientV2;
import lombok.RequiredArgsConstructor;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.util.StringUtils;

@Configuration
@RequiredArgsConstructor
public class MilvusConfig {

    private final KnowledgeProperties properties;

    @Bean(destroyMethod = "close")
    public MilvusClientV2 milvusClientV2() {
        KnowledgeProperties.Milvus m = properties.getMilvus();
        ConnectConfig.ConnectConfigBuilder builder = ConnectConfig.builder()
                .uri(m.getUri());
        if (StringUtils.hasText(m.getToken())) {
            builder.token(m.getToken());
        }
        return new MilvusClientV2(builder.build());
    }
}
