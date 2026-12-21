#!/bin/bash
# Choix de l'identité de signature, sur un trousseau simulé : aucune clé réelle n'est lue.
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
    local identite="" runtime=0
    while [ $# -gt 0 ]; do
        case "$1" in
            --sign) identite="$2"; shift ;;
            --options) [ "$2" = runtime ] && runtime=1; shift ;;
        esac
        shift
    done
    [ "$identite" = "$attendu" ] || { echo "« $cas » : signé par « $identite », attendu « $attendu »" >&2; exit 1; }
    [ "$runtime" = 1 ] || { echo "« $cas » : signé sans runtime durci" >&2; exit 1; }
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
