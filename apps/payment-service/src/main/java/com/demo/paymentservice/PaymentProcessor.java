package com.demo.paymentservice;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.kafka.annotation.KafkaListener;
import org.springframework.kafka.core.KafkaTemplate;
import org.springframework.stereotype.Service;

@Service
public class PaymentProcessor {

    private static final Logger log = LoggerFactory.getLogger(PaymentProcessor.class);
    private final KafkaTemplate<String, String> kafkaTemplate;

    public PaymentProcessor(KafkaTemplate<String, String> kafkaTemplate) {
        this.kafkaTemplate = kafkaTemplate;
    }

    @KafkaListener(topics = "orders", groupId = "payment-service-group")
    public void processOrder(String orderPayload) {
        log.info("Received order for payment processing: {}", orderPayload);

        try {
            Thread.sleep(100); // simulate payment processing
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }

        String paymentEvent = orderPayload + ", paymentStatus=COMPLETED";
        log.info("Payment processed successfully, publishing event");
        kafkaTemplate.send("payments", paymentEvent);
    }
}
