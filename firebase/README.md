# Backend Firebase SafeTrack (Plan Spark 100 % gratuit)

## Contenu
- `firestore.rules` : règles d'accès strictes (`users`, `contactInvites`, `locations`, `emergencies`, `devices`) conçues pour fonctionner sans Cloud Functions sur le plan Spark gratuit.
- `firestore.indexes.json` : index composites pour requêtes `locations`, `emergencies` et `contactInvites`.
- `functions/` : code de référence conservé si vous passez ultérieurement sur le plan Blaze.

## Déploiement sur plan gratuit Spark (depuis `firebase/`)
```powershell
firebase login
firebase use --add
firebase deploy --only firestore:rules,firestore:indexes
```

## Liaison avec l'application iOS et GitHub Actions
1. Dans la console Firebase, activez **Authentication (E-mail/Mot de passe)** et **Cloud Firestore**.
2. Ajoutez une application iOS (`com.safetrack.app`) et placez `GoogleService-Info.plist` dans `SafeTrack/Resources/`.
3. Pour inclure `GoogleService-Info.plist` automatiquement dans les builds **GitHub Actions** sans le commiter sur GitHub :
   - Encodez votre fichier en base64 sous PowerShell :
     ```powershell
     [Convert]::ToBase64String([IO.File]::ReadAllBytes("SafeTrack\Resources\GoogleService-Info.plist")) | Set-Clipboard
     ```
   - Dans votre dépôt GitHub → **Settings → Secrets and variables → Actions → New repository secret**, créez le secret **`GOOGLE_SERVICE_INFO_PLIST_BASE64`** avec cette valeur.
