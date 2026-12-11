package dev.featureflags.web;

import dev.featureflags.config.FlagProperties;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

/** Every response says which region served it, so failover is visible from curl or k6. */
@Component
public class RegionHeaderFilter extends OncePerRequestFilter {

    private final String region;

    public RegionHeaderFilter(FlagProperties props) {
        this.region = props.region();
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response,
            FilterChain chain) throws ServletException, IOException {
        response.setHeader("X-Served-By-Region", region);
        chain.doFilter(request, response);
    }
}
