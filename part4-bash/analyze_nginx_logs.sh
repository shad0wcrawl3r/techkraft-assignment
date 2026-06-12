#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <log_file>"
  exit 1
fi

LOGFILE=$1

if [[ ! -f $LOGFILE ]]; then
  echo "File ${LOGFILE} does not exist"
  exit 1
fi

if [[ ! -r $LOGFILE ]]; then
  echo "File ${LOGFILE} is not readable"
  exit 1
fi

## Assuming  the combined log format for nginx

TOTAL=$(awk 'NF >=9' $LOGFILE | wc -l) # Count lines where more than or eq to 9 fields
# ALL_IPS=$(awk 'NF >=9' $LOGFILE | cut -d ' ' -f 1 | sort) # Just the IPs
# UNIQUE_IPS=$(echo $ALL_IPS | uniq | wc -l) # Count unique IPs
UNIQUE_IPS=$(awk 'NF >=9 {print $1}' $LOGFILE | sort -u | wc -l)
# echo $TOTAL $UNIQUE_IPS
# TOP_IPS=$($ALL_IPS | sort | uniq -c | sort -nr | head -n 10)                                      # Top 10 IPs
# TOP_ENDPOINTS=$(awk 'NF >=9' $LOGFILE | cut -d ' ' -f 9 | sort | uniq -c | sort -nr | head -n 10) # Top 10 endpoints

# how this works,
# awk 'NF >=9' gives valid lines
# cut splits by space, and gives the 9th field
# we sort the field, then use uniq to get unique values, which is counted by wc

## Fetch the 9th field, grep 4nn or 5nn
# set -x
ERR_4XX=$(awk 'NF >= 9 {print $9}' "$LOGFILE" | (grep -E '^4[0-9]{2}' | wc -l) || echo) ## without the echo, thanks to super powerful set -e, this will fail if grep fails
ERR_5XX=$(awk 'NF >= 9 {print $9}' "$LOGFILE" | (grep -E '^5[0-9]{2}' | wc -l) || echo) ## echo makes it so that, if grep fails, echo will trigger, causing safe exit

# echo $ERR_4XX $ERR_5X

echo "=== Nginx Log Analysis Report ==="
echo "Log file       : $LOGFILE"
echo "Total requests : $TOTAL"
echo "Unique IPs     : $UNIQUE_IPS"
echo "4xx errors     : $ERR_4XX"
echo "5xx errors     : $ERR_5XX"

echo
echo "=== Top 10 IPs ==="
awk 'NF >= 9 {print $1}' "$LOGFILE" |
  sort |
  uniq -c |
  sort -nr |
  head -n 10

echo
echo "=== Top 10 Endpoints ==="
awk 'NF >= 9 {print $7}' "$LOGFILE" |
  sort |
  uniq -c |
  sort -nr |
  head -n 10
