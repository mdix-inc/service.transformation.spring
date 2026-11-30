package org.mdmi.rt.service.web;

import java.io.InputStream;
import java.util.Properties;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationRunner;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.autoconfigure.cache.CacheProperties.Caffeine;
import org.springframework.context.annotation.Bean;
import org.springframework.web.servlet.config.annotation.CorsRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

@SpringBootApplication
public class Application {
	@Value("${origins.url}")
	private String[] url;

	Caffeine needed;

	/**
	 * Eagerly loads the X12 EDI processor classes at startup so their static
	 * blocks pre-compile the DFDL schemas during boot instead of inside the
	 * first request. Tolerates images built without the EDI processor jar.
	 */
	@Bean
	public ApplicationRunner ediSchemaWarmUp() {
		Logger log = LoggerFactory.getLogger(Application.class);
		return args -> {
			for (String cls : new String[] {
				"org.mdmi.processors.edi.X12EDIPreProcessor",
				"org.mdmi.processors.edi.X12EDIPostProcessor" }) {
				try {
					Class.forName(cls);
				} catch (ClassNotFoundException e) {
					log.info("Skipping warmup for {} (not on classpath)", cls);
				} catch (Throwable t) {
					log.error("Warmup failed for {}", cls, t);
				}
			}
		};
	}

	@Bean
	public WebMvcConfigurer corsConfigurer() {
		return new WebMvcConfigurer() {
			@Override
			public void addCorsMappings(CorsRegistry registry) {
				registry.addMapping("/**").allowedOrigins(url).allowedMethods("GET", "HEAD", "PUT");
			}
		};
	}

	public static void main(String[] args) throws Exception {

		Properties prop = new Properties();
		InputStream xxx = Application.class.getClassLoader().getResourceAsStream("version.properties");
		if (xxx != null) {
			prop.load(xxx);
			String RUNTIMEVERSION = prop.getProperty("version");
			String RUNTIMEBUILD = prop.getProperty("build.date");
			System.setProperty("mdmi.engine.version", RUNTIMEVERSION + " :: " + RUNTIMEBUILD);
		}

		SpringApplication.run(Application.class, args);
	}
}
