FROM --platform=linux/amd64 alpine:3.19

RUN apk add --no-cache curl bash jq

COPY generate-traffic.sh /app/generate-traffic.sh
RUN chmod +x /app/generate-traffic.sh

ENTRYPOINT ["/app/generate-traffic.sh"]
