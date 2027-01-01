#!/bin/bash


### get arguments
while getopts d:a:i: option
do
case "${option}"
in
a) TOKEN=${OPTARG};;
d) domain_name=${OPTARG};;
i) IP=${OPTARG};;
esac
done

if [ "$TOKEN" == "" ] || [ "$domain_name" == "" ]; then
	echo "API key and domain name are required"
	exit 1
fi


root_domain=$(echo "$domain_name" | awk -F\. '{print $(NF-1) FS $NF}')

###check if its a root domain ro subdomain
if [ "$domain_name" = "$root_domain" ] ; then
	subdomain="@"
else
	subdomain="${domain_name%."$root_domain"}"
fi

### get current IP From Arvancloud DNS
data=$(curl -s -L -X GET \
   "https://napi.arvancloud.ir/cdn/4.0/domains/$root_domain/dns-records" \
   -H "Content-Type: application/json" \
   -H "Accept: application/json" \
   -H "Authorization: ${TOKEN}")
current_IP=$(jq -r --arg name "$subdomain" '.data[] | select(.type=="a" and .name==$name) | .value[].ip' <<<"$data" 2> /dev/null | head -n 1)
domain_id=$(jq -r --arg name "$subdomain" '.data[] | select(.type=="a" and .name==$name) | .id' <<<"$data" 2> /dev/null | head -n 1)

### get system's current IP
if [ "$IP" == "" ]; then
	response=$(curl -s -o /dev/null -w ''%{http_code}'' icanhazip.com);
	if [ "${response}" != "200" ]; then
		response=$(curl -s https://ident.me)
		IP=$response
	else
		response=$(curl -s  https://ip.seeip.org)
		IP=$response
	fi
fi

### set System's current IP into Arvancloud DNS
if  [ "${current_IP}" == "${IP}" ] ; then
	echo "No action Needed"
else
    if [ "${domain_id}" != "" ]; then
	    PutNewIP=$(curl -s -L -X PUT "https://napi.arvancloud.ir/cdn/4.0/domains/$root_domain/dns-records/$domain_id" \
       -H "Content-Type: application/json" \
       -H "Accept: application/json" \
       -H "Authorization: ${TOKEN}" \
       -d "$(jq -cn --arg name "$subdomain" --arg ip "$IP" '{name: $name, type: "a", value: [{ip: $ip}]}')")
   else
       PutNewIP=$(curl -s -L -X POST "https://napi.arvancloud.ir/cdn/4.0/domains/$root_domain/dns-records/" \
       -H "Content-Type: application/json" \
       -H "Accept: application/json" \
       -H "Authorization: ${TOKEN}" \
       -d "$(jq -cn --arg name "$subdomain" --arg ip "$IP" '{name: $name, type: "a", value: [{ip: $ip}]}')")
   fi
echo $PutNewIP
fi
