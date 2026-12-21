package com.example.training.common;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.net.http.HttpClient;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Duration;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.cloud.client.loadbalancer.LoadBalanced;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Primary;
import org.springframework.http.HttpStatus;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.web.client.RestClient;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.web.servlet.HandlerInterceptor;
import org.springframework.web.servlet.config.annotation.InterceptorRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

@Configuration
public class InternalApi implements WebMvcConfigurer {
    private static final String HEADER = "X-Internal-Service-Key";
    private final String key;
    private final String metricsKey;

    public InternalApi(@Value("${INTERNAL_SERVICE_KEY}") String key,
            @Value("${OPS_METRICS_KEY:}") String metricsKey) {
        if (key.length() < 32 || key.startsWith("CHANGE_ME")) {
            throw new IllegalArgumentException("Configure INTERNAL_SERVICE_KEY with at least 32 characters");
        }
        this.key = key;
        this.metricsKey = metricsKey;
    }

    @Override
    public void addInterceptors(InterceptorRegistry registry) {
        registry.addInterceptor(new HandlerInterceptor() {
            @Override
            public boolean preHandle(HttpServletRequest request, HttpServletResponse response, Object handler) {
                if (!matches(key, request.getHeader(HEADER))) {
                    throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "INTERNAL_AUTH_REQUIRED");
                }
                return true;
            }
        }).addPathPatterns("/internal/**");
    }

    @Bean
    org.springframework.boot.web.servlet.FilterRegistrationBean<jakarta.servlet.Filter> metricsAccess() {
        var filter = new org.springframework.boot.web.servlet.FilterRegistrationBean<jakarta.servlet.Filter>();
        filter.addUrlPatterns("/actuator/metrics", "/actuator/metrics/*");
        filter.setFilter((request, response, chain) -> {
            var http = (HttpServletRequest) request;
            if (metricsKey.length() < 32 || metricsKey.startsWith("CHANGE_ME")
                    || !matches(metricsKey, http.getHeader("X-Ops-Metrics-Key"))) {
                ((HttpServletResponse) response).sendError(401);
                return;
            }
            chain.doFilter(request, response);
        });
        return filter;
    }

    private static boolean matches(String configured, String supplied) {
        return supplied != null && MessageDigest.isEqual(configured.getBytes(StandardCharsets.UTF_8),
                supplied.getBytes(StandardCharsets.UTF_8));
    }

    @Bean
    @Primary
    RestClient.Builder directRestClientBuilder() {
        return RestClient.builder();
    }

    @Bean
    @LoadBalanced
    RestClient.Builder internalRestClientBuilder(
            @Value("${provider.connect-timeout:700ms}") Duration connectTimeout,
            @Value("${provider.read-timeout:1500ms}") Duration readTimeout) {
        var client = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1)
                .connectTimeout(connectTimeout).build();
        var factory = new JdkClientHttpRequestFactory(client);
        factory.setReadTimeout(readTimeout);
        return RestClient.builder().requestFactory(factory).defaultHeader(HEADER, key)
                .requestInterceptor((request, body, execution) -> {
                    String id = CorrelationFilter.currentId();
                    if (id != null) {
                        request.getHeaders().set(CorrelationFilter.HEADER, id);
                    }
                    return execution.execute(request, body);
                });
    }
}
