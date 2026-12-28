# Backend Firebase SafeTrack (Phase 2)

## Contenu
- `firestore.rules` : règles d'accès strictes (`users`, `contactInvites`, `locations`, `emergencies`, `devices`, `securityLogs`).
- `firestore.indexes.json` : index composites pour requêtes `locations` et `emergencies`.
- `functions/` : Cloud Functions TypeScript (Node 22) pour l'invitation sécurisée de proches, la révocation, les journaux de sécurité et l'envoi FCM/APNs sans fuite de coordonnées GPS sur écran verrouillé.

## Commandes de déploiement (depuis ce dossier `firebase/`)
```powershell
firebase login
firebase use --add
firebase deploy --only firestore:rules,firestore:indexes,functions
```

## Liaison avec l'application iOS
1. Dans la console Firebase, activez **Authentication (E-mail/Mot de passe)**, **Cloud Firestore** et **Cloud Messaging**.
2. Ajoutez une application iOS avec le Bundle ID `com.safetrack.app` et téléchargez `GoogleService-Info.plist`.
3. Placez `GoogleService-Info.plist` dans `SafeTrack/Resources/` (attention : ce fichier est ignoré par `.gitignore` pour ne pas exposer votre configuration).
4. Pour les notifications push APNs sur iPhone physique, importez votre clé `.p8` APNs (depuis un compte Apple Developer) dans **Paramètres du projet → Cloud Messaging → Configuration de l'app Apple**.
