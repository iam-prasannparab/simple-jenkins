package com.example.simpleapp;

import java.time.LocalDateTime;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class HelloController {

    @GetMapping("/")
    public Map<String, String> home() {
        Map<String, String> response = new LinkedHashMap<>();
        response.put("application", "simple-app");
        response.put("status", "running");
        response.put("message", "Welcome to the simple-jenkins CI/CD demo");
        return response;
    }

    @GetMapping("/api/hello")
    public Map<String, String> hello(@RequestParam(defaultValue = "World") String name) {
        Map<String, String> response = new LinkedHashMap<>();
        response.put("message", "Hello " + name);
        response.put("time", LocalDateTime.now().toString());
        return response;
    }
}
