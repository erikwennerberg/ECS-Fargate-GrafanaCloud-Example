FROM --platform=linux/amd64 grafana/alloy:v1.3.1

COPY config.alloy /etc/alloy/config.alloy

EXPOSE 4317 4318 12345

ENTRYPOINT ["/bin/alloy"]
CMD ["run", "/etc/alloy/config.alloy", "--server.http.listen-addr=0.0.0.0:12345"]
