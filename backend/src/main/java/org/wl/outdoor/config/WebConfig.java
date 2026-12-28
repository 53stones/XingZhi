package org.wl.outdoor.config;

import org.springframework.context.annotation.Configuration;
import org.springframework.web.servlet.config.annotation.CorsRegistry;
import org.springframework.web.servlet.config.annotation.InterceptorRegistry;
import org.springframework.web.servlet.config.annotation.ResourceHandlerRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

import java.nio.file.Path;
import java.nio.file.Paths;

@Configuration
public class WebConfig implements WebMvcConfigurer {
    private final AdminTokenInterceptor adminTokenInterceptor;
    private final AppUserTokenInterceptor appUserTokenInterceptor;

    public WebConfig(AdminTokenInterceptor adminTokenInterceptor, AppUserTokenInterceptor appUserTokenInterceptor) {
        this.adminTokenInterceptor = adminTokenInterceptor;
        this.appUserTokenInterceptor = appUserTokenInterceptor;
    }

    @Override
    public void addInterceptors(InterceptorRegistry registry) {
        registry.addInterceptor(adminTokenInterceptor)
                .addPathPatterns("/admin/**")
                .excludePathPatterns("/admin/login");

        registry.addInterceptor(appUserTokenInterceptor)
                .addPathPatterns("/app/**")
                .excludePathPatterns("/app/auth/login", "/app/auth/register", "/app/location/info");
    }

    @Override
    public void addResourceHandlers(ResourceHandlerRegistry registry) {
        Path uploadRoot = Paths.get("uploads").toAbsolutePath().normalize();
        for (String subDir : new String[]{"avatars", "chat"}) {
            String location = uploadRoot.resolve(subDir).toUri().toString();
            if (!location.endsWith("/")) {
                location = location + "/";
            }
            registry.addResourceHandler("/uploads/" + subDir + "/**")
                    .addResourceLocations(location);
        }
    }

    @Override
    public void addCorsMappings(CorsRegistry registry) {
        registry.addMapping("/**")
                .allowedOriginPatterns("*")
                .allowedMethods("GET", "POST", "PUT", "DELETE", "OPTIONS")
                .allowedHeaders("*")
                .allowCredentials(true);
    }
}
