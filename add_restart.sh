  ### Restart old node after REPLACENODE ###
  echo "Restarting old Solr node: ${OLD_NODES[$i]}"
  ssh -o StrictHostKeyChecking=no ec2-user@${OLD_NODES[$i]} "sudo systemctl restart solr"
  if [ $? -ne 0 ]; then
    echo "Failed to restart Solr on ${OLD_NODES[$i]}"
    exit 1
  fi
  echo "Restarted Solr on ${OLD_NODES[$i]} successfully."
  ##########################################

  ### Health check after restart ###
  echo "Waiting for Solr to respond on ${OLD_NODES[$i]}..."
  retry=0
  max_retries=30
  while true; do
    STATUS_CODE=$(curl -s -o /dev/null -w "%{http_code}" -k "https://${OLD_NODES[$i]}:8983/solr/admin/info/system")
    if [ "$STATUS_CODE" -eq 200 ]; then
      echo "Solr is healthy on ${OLD_NODES[$i]}"
      break
    fi
    if [ "$retry" -ge "$max_retries" ]; then
      echo "Timeout waiting for Solr to become healthy on ${OLD_NODES[$i]}"
      exit 1
    fi
    sleep 5
    ((retry++))
  done
  ##################################
