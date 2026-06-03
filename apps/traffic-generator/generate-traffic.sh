#!/bin/bash

ORDER_SERVICE_URL="${ORDER_SERVICE_URL:-http://order-service.kering-otel-demo.local:8080}"
INTERVAL_SECONDS="${INTERVAL_SECONDS:-5}"
BATCH_SIZE="${BATCH_SIZE:-3}"

ITEMS=("Widget" "Gadget" "Sprocket" "Flange" "Capacitor" "Resistor" "Sensor" "Module" "Bracket" "Connector")
CUSTOMERS=("Acme Corp" "Initech" "Globex" "Umbrella Corp" "Stark Industries" "Wayne Enterprises" "Cyberdyne" "Tyrell Corp")

random_item() {
  echo "${ITEMS[$((RANDOM % ${#ITEMS[@]}))]}"
}

random_customer() {
  echo "${CUSTOMERS[$((RANDOM % ${#CUSTOMERS[@]}))]}"
}

random_quantity() {
  echo $(( (RANDOM % 20) + 1 ))
}

random_price() {
  local base=$(( (RANDOM % 500) + 5 ))
  echo "${base}.$(( RANDOM % 100 ))"
}

echo "Traffic Generator starting..."
echo "  Target: ${ORDER_SERVICE_URL}"
echo "  Interval: ${INTERVAL_SECONDS}s"
echo "  Batch Size: ${BATCH_SIZE}"
echo ""

# Wait for order-service to be ready
echo "Waiting for order-service to be healthy..."
for i in $(seq 1 60); do
  if curl -sf "${ORDER_SERVICE_URL}/api/orders/health" > /dev/null 2>&1; then
    echo "order-service is ready!"
    break
  fi
  if [ $i -eq 60 ]; then
    echo "WARNING: order-service not healthy after 5 minutes, starting anyway..."
  fi
  sleep 5
done

echo ""
echo "Generating traffic..."
TOTAL_ORDERS=0

while true; do
  for i in $(seq 1 "$BATCH_SIZE"); do
    ITEM=$(random_item)
    CUSTOMER=$(random_customer)
    QTY=$(random_quantity)
    PRICE=$(random_price)

    PAYLOAD=$(cat <<EOF
{
  "item": "${ITEM}",
  "customer": "${CUSTOMER}",
  "quantity": ${QTY},
  "price": ${PRICE}
}
EOF
)

    RESPONSE=$(curl -sf -X POST "${ORDER_SERVICE_URL}/api/orders" \
      -H "Content-Type: application/json" \
      -d "$PAYLOAD" 2>&1)

    if [ $? -eq 0 ]; then
      TOTAL_ORDERS=$((TOTAL_ORDERS + 1))
      ORDER_ID=$(echo "$RESPONSE" | jq -r '.orderId // "unknown"' 2>/dev/null)
      echo "[$(date '+%H:%M:%S')] Order #${TOTAL_ORDERS} created: ${ORDER_ID} - ${QTY}x ${ITEM} for ${CUSTOMER} @ \$${PRICE}"
    else
      echo "[$(date '+%H:%M:%S')] ERROR: Failed to create order - ${RESPONSE}"
    fi

    # Small delay between orders in a batch
    sleep 0.5
  done

  echo "[$(date '+%H:%M:%S')] --- Batch complete. Total orders: ${TOTAL_ORDERS}. Sleeping ${INTERVAL_SECONDS}s ---"
  sleep "$INTERVAL_SECONDS"
done
