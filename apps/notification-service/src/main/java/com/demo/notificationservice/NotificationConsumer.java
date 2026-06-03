package com.demo.notificationservice;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.kafka.annotation.KafkaListener;
import org.springframework.stereotype.Service;

@Service
public class NotificationConsumer {

    private static final Logger log = LoggerFactory.getLogger(NotificationConsumer.class);

    @KafkaListener(topics = "payments", groupId = "notification-service-group")
    public void handlePaymentEvent(String paymentPayload) {
        log.info("Received payment event: {}", paymentPayload);
        log.info("Sending notification for completed payment");

        try {
            Thread.sleep(50); // simulate sending notification
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }

        log.info("Notification sent successfully");
    }
}
