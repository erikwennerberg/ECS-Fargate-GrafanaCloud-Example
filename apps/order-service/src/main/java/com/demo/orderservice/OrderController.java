package com.demo.orderservice;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.kafka.core.KafkaTemplate;
import org.springframework.web.bind.annotation.*;

import java.util.Map;
import java.util.UUID;

@RestController
@RequestMapping("/api/orders")
public class OrderController {

    private static final Logger log = LoggerFactory.getLogger(OrderController.class);
    private final KafkaTemplate<String, String> kafkaTemplate;

    public OrderController(KafkaTemplate<String, String> kafkaTemplate) {
        this.kafkaTemplate = kafkaTemplate;
    }

    @PostMapping
    public Map<String, String> createOrder(@RequestBody Map<String, Object> order) {
        String orderId = UUID.randomUUID().toString();
        order.put("orderId", orderId);
        order.put("status", "CREATED");

        String payload = order.toString();
        log.info("Creating order: {}", orderId);
        kafkaTemplate.send("orders", orderId, payload);
        log.info("Order published to Kafka: {}", orderId);

        return Map.of("orderId", orderId, "status", "CREATED");
    }

    @GetMapping("/health")
    public Map<String, String> health() {
        return Map.of("status", "UP", "service", "order-service");
    }
}
