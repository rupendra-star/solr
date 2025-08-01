#!/bin/bash

###
# Configuraton parameters
###
####
#Variables
ENV_NAME=$1
SOLR_HOST=$2
NEW_NODE_GROUP=$3
OLD_NODE_GROUP=none

NUM_NODES=$(curl -s -L -k "https://${SOLR_HOST}:8983/solr/admin/collections?action=CLUSTERSTATUS"| jq .cluster.live_nodes | jq length -r)
if [ "${NUM_NODES}" != 6 ]
then
  echo "Please check the nodes are all live.  There are ${NUM_NODES} but expected 6"
  exit 1
else
  echo "We have all 6 nodes live."
fi

for status in $(curl -s -L -k "https://${SOLR_HOST}:8983/solr/admin/collections?action=CLUSTERSTATUS"| jq -r .cluster.collections[].shards[].state)
do
  if [ "${status}" != "active" ]
  then
    echo "status should be active for all nodes.  please check the status"
    exit 2
  fi
done


timestamp=$(date +%s)

# Suggestion: we can just make each of the collections stored in AWS that we want to rehydrate.  Then for each of those collections, we can rehydrate them.  Also, we can use JQ command to calculate the number of shards that are in that collection as the array size for "shards" is the answer to that.  So the number of shards would be calculated.  Replica type is always tlog for now - no use for NRT yet.
####
A_NODES=("solr-000-a-1.${ENV_NAME}.nit-int-search.awscfs.frb.pvt" "solr-000-a-2.${ENV_NAME}.nit-int-search.awscfs.frb.pvt" "solr-000-a-3.${ENV_NAME}.nit-int-search.awscfs.frb.pvt")
B_NODES=("solr-000-b-1.${ENV_NAME}.nit-int-search.awscfs.frb.pvt" "solr-000-b-2.${ENV_NAME}.nit-int-search.awscfs.frb.pvt" "solr-000-b-3.${ENV_NAME}.nit-int-search.awscfs.frb.pvt")



echo "SOLR_HOST is $SOLR_HOST"
echo "NEW_NODE_GROUP is $NEW_NODE_GROUP"

OLD_NODE_GROUP=none

echo "NEW_NODE_GROUP is $NEW_NODE_GROUP"
if [ "${NEW_NODE_GROUP}" = "a" ]
then
  echo "Setting OLD_NODE_GROUP to b and NEW_NODE_GROUP to a"
  OLD_NODE_GROUP="b"
  NEW_NODES=("${A_NODES[@]}")
  OLD_NODES=("${B_NODES[@]}")
  echo "new nodes are set to ${NEW_NODES[*]}"
  echo "old nodes are set to ${OLD_NODES[*]}"
fi

if [ "${NEW_NODE_GROUP}" = "b" ]
then
  echo "Setting OLD_NODE_GROUP to a and NEW_NODE_GROUP to b"
  OLD_NODE_GROUP="a"
  NEW_NODES=("${B_NODES[@]}")
  OLD_NODES=("${A_NODES[@]}")
  echo "new nodes are set to ${NEW_NODES[*]}"
  echo "old nodes are set to ${OLD_NODES[*]}"
fi

if [ "${OLD_NODE_GROUP}" = "none" ]
then
  echo "Unknown new node group [" $NEW_NODE_GROUP "] value must be a or b."
  exit 1
fi

echo "NEW NODE GROUP ${NEW_NODE_GROUP}"
echo "OLD NODE GROUP ${OLD_NODE_GROUP}"
#TODO: ensure the new node group has no collections
echo "checking that all the new nodes have no collections in them..."

NEW_NODE_SIZE=${#NEW_NODES[@]}
echo "number of NEW_NODES is ${NEW_NODE_SIZE}"
OLD_NODE_SIZE=${#OLD_NODES[@]}
echo "number of OLD_NODES is ${OLD_NODE_SIZE}"

if [ "$NEW_NODE_SIZE" -ne "$OLD_NODE_SIZE" ]
then
 echo "array mismatch! new and old nodes should be the same size"
 exit 2
fi

for i in $(seq 0 $((NEW_NODE_SIZE - 1)));
do
   echo new_node ${NEW_NODES[$i]};
   echo old_node ${OLD_NODES[$i]};
   ASYNC_ID=${timestamp}${OLD_NODE_GROUP}${i}${NEW_NODE_GROUP}${i}
   curl -L -k "https://${SOLR_HOST}:8983/solr/admin/collections?action=REPLACENODE&sourceNode=${OLD_NODES[$i]}:8983_solr&targetNode=${NEW_NODES[$i]}:8983_solr&async=${ASYNC_ID}"
   sleep 1
   ASYNC_STATUS=$(curl -s -L -k "https://${SOLR_HOST}:8983/solr/admin/collections?action=REQUESTSTATUS&requestid=${ASYNC_ID}" | jq -r '.status.state')
   while [ "${ASYNC_STATUS}" == "running" ]
   do
     echo "Process is still ${ASYNC_STATUS}"
     sleep 5
     ASYNC_STATUS=$(curl -s -L -k "https://${SOLR_HOST}:8983/solr/admin/collections?action=REQUESTSTATUS&requestid=${ASYNC_ID}" | jq -r '.status.state')
   done
   if [ "${ASYNC_STATUS}" != "completed" ]
   then
     echo "Process stopped running but not marked as completed.  Status: ${ASYNC_STATUS}.  Exiting"
     exit 1
   fi
   echo "Ensuring that all nodes are green and none are recovering"

   not_active_statuses=$(curl -s -L -k "https://${SOLR_HOST}:8983/solr/admin/collections?action=CLUSTERSTATUS"| jq  .cluster.collections[].shards[].state -r | grep -v active)
   while [ -n "${not_active_statuses}" ];
   do
     #TODO: let's add a timeout so it's not forever
      sleep 5
      not_active_statuses=$(curl -s -L -k "https://${SOLR_HOST}:8983/solr/admin/collections?action=CLUSTERSTATUS"| jq  .cluster.collections[].shards[].state -r | grep -v active)
   done;
   echo "Everything is active"

done

#  exit 2
#
# RUNNING
# {
 #  "responseHeader":{
 #    "status":0,
 #    "QTime":3},
 #  "status":{
 #    "state":"running",
 #    "msg":"found [a3b3] in running tasks"}}
 # COmpleted:
 #{
   #  "responseHeader":{
   #    "status":0,
   #    "QTime":4},
   #  "success":"REPLACENODE action completed successfully from  : solr-000-b-3.dev.nit-int-search.awscfs.frb.pvt:8983_solr to : solr-000-a-3.dev.nit-int-search.awscfs.frb.pvt:8983_solr",
   #  "status":{
   #    "state":"completed",
   #    "msg":"found [a3b3] in completed tasks"}}


#  ALL_NODES=$(curl -s https://${SOLR_HOST}:8983/api/c/$COLLECTION | jq '.cluster.live_nodes')
#  NUM_ALL_NODES=$(curl -s https://${SOLR_HOST}:8983/api/c/$COLLECTION | jq '.cluster.live_nodes | length')
#  echo $ALL_NODES
#
#  RUNNING_NODES=$(curl -s https://${SOLR_HOST}:8983/api/c/$COLLECTION | jq '[.cluster.collections.'"$COLLECTION"'.shards.shard1.replicas[].node_name]')
#
#  echo $OLD_NODES
#
#  EMPTY_NODES=$(jq -cn "${ALL_NODES} as \$A | ${OLD_NODES} as \$B | (\$A - \$B)")
#  echo $EMPTY_NODES
#
#  # Exit the script if there are not any new nodes to move the replicas, for example
#  # if there are already replicas on every node, which can occur if the script is
#  # and there is only one group running, or both groups are running and there is a
#  # replica on every node.
#  if [ $NUM_ALL_NODES -le $NUM_OLD_NODES ]; then
#    echo "not enough nodes to move replicas, exiting"
#    exit 2
#  fi

