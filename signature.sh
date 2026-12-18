#!/bin/bash
# signature.sh — sourcé par build.sh : choisit l'identité de signature et
# expose `signer <chemin> <identifiant> [--deep]`.
#
# Pourquoi : l'autorisation Accessibilité (TCC) est liée à l'identité de code.
# Signée ad hoc, l'app change d'identité à chaque build : la case reste cochée
# dans Réglages Système mais macOS ne la lui applique plus — il faut la
# redonner après chaque build. Avec un certificat stable, on autorise une fois.
#
# Ordre de préférence, le même dans toutes les apps Synseria :
#   1. Developer ID Application   (distribution, notarisable)
#   2. Apple Development de l'équipe personnelle 339WUY8TXY (compte gratuit :
#      pas de notarisation), puis tout autre Apple Development
#   3. ad hoc, aussi en CI et pour toute distribution (DISTRIBUTION=1).
#
# Changer d'identité peut demander de réautoriser l'Accessibilité et la capture d'écran.
EQUIPE_SIGNATURE="339WUY8TXY"

_choisir_identite() {
    local identites nom developpement=""
    identites="$(security find-identity -v -p codesigning 2>/dev/null | grep -o '"[^"]*"' | tr -d '"' || true)"
    while IFS= read -r nom; do
        case "$nom" in
            "Developer ID Application: "*) printf '%s\n' "$nom"; return ;;
            "Apple Development: "*) [ -n "$developpement" ] || developpement="$nom" ;;
        esac
    done <<< "$identites"

    while IFS= read -r nom; do
        [[ "$nom" == "Apple Development: "* ]] || continue
        if security find-certificate -c "$nom" -p 2>/dev/null | openssl x509 -noout -subject 2>/dev/null \
            | grep -Eq "OU *= *$EQUIPE_SIGNATURE([, /]|$)"; then
            printf '%s\n' "$nom"
            return
        fi
    done <<< "$identites"
    printf '%s\n' "$developpement"
}

IDENTITE_SIGNATURE=""
if [ "${DISTRIBUTION:-0}" != "1" ]; then
    IDENTITE_SIGNATURE="$(_choisir_identite)"
fi
unset -f _choisir_identite

if [ -n "$IDENTITE_SIGNATURE" ]; then
    echo "[signature] 🔏 $IDENTITE_SIGNATURE"
elif [ "${DISTRIBUTION:-0}" = "1" ]; then
    echo "[signature] build à distribuer : signature ad hoc"
else
    echo "[signature] ⚠️  aucune identité : signature ad hoc — l'Accessibilité sera à réautoriser après chaque build."
fi

# signer <chemin> <identifiant> [--deep]
signer() {
    local chemin="$1" identifiant="$2"; shift 2
    codesign --force "$@" --sign "${IDENTITE_SIGNATURE:--}" --identifier "$identifiant" "$chemin"
}
