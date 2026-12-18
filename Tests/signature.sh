#!/bin/bash
# Choix de la signature sur un trousseau simulé, sans accès à une clé réelle.
set -euo pipefail
cd "$(dirname "$0")/.."

security() {
    case "$1" in
        find-identity) printf '%s\n' "$inventaire" ;;
        find-certificate) printf '%s\n' "$3" ;;
        *) return 1 ;;
    esac
}
openssl() {
    local nom
    read -r nom
    if [ "$nom" = "$personnelle" ]; then echo 'OU = 339WUY8TXY, CN = Test'; else echo 'OU = AUTRE'; fi
}
codesign() {
    [ "$1" = --force ] && [ "$2" = --sign ] && [ "$3" = "$attendu" ] || {
        echo "Signature inattendue pour $cas" >&2
        exit 1
    }
}

verifier() (
    local cas="$1" attendu="$2" inventaire="$3" DISTRIBUTION="${4:-0}"
    source ./signature.sh >/dev/null
    signer exemple.app fr.synseria.Synfus
)

ancienne='"Synfus Dev"'
autre='Apple Development: Autre'
personnelle='Apple Development: Équipe'
distribution='Developer ID Application: Équipe'
liste="$(printf '"%s"\n' "$autre" "$personnelle" "$distribution")"
verifier "trousseau vide" - ""
verifier "ancien certificat seul" - "$ancienne"
verifier "autre équipe" "$autre" "$ancienne
\"$autre\""
verifier "équipe personnelle" "$personnelle" "\"$autre\"
\"$personnelle\""
verifier "Developer ID" "$distribution" "$liste"
verifier "version distribuée" - "$liste" 1
