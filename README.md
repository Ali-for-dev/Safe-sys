# SafeTrack — Prototype iOS de géolocalisation et d'alerte d'urgence

## Phase actuelle : Phase 1 — MVP iOS
Application iOS native **Swift / SwiftUI** (cible iOS 17+) générée via **XcodeGen** (`project.yml`) et compilée/testée automatiquement sur **GitHub Actions (`macos-latest`)**.

### Fonctionnalités incluses en Phase 1
- Architecture modulaire MVVM (`App/`, `Models/`, `Views/`, `ViewModels/`, `Services/`, `Managers/`, `Utilities/`).
- Acquisition GPS via `CoreLocation` (`LocationService`) avec 3 modes de précision et affichage transparent de la précision (`± m`) et de l'ancienneté de la position.
- Gestion progressive des permissions (`PermissionManager`).
- Carte `MapKit` (`MapView`) avec cercle d'incertitude GPS et ouverture d'itinéraire dans Plans.
- Déclenchement SOS manuel (`SOSView`) par appui prolongé (2 s) + retour haptique + fenêtre d'annulation de 5 s + historique local (`EmergencyHistoryView`).
- Surveillance réseau (`NWPathMonitor`) et batterie (`UIDevice`).

### Feuille de route ajustée
- **Phase 1 (actuelle)** : MVP iOS Swift/SwiftUI + CI macOS.
- **Phase 2** : Backend Firebase (Auth, Firestore, Security Rules, FCM/APNs, vue Proche + accusé de réception).
- **Phase 3** : Suivi en arrière-plan (`Always`), file de synchronisation hors-ligne et gestion batterie.
- **Phase 4** : Détection expérimentale de chute via `CoreMotion` + confirmation anti-faux-positifs.
- **Phase finale** : Notification complémentaire via **Webhook Discord** exécutée exclusivement côté backend sécurisé (Cloud Functions), sans exposer l'URL dans l'app iOS. *(Extension IoT ESP32/LoRa hors périmètre prioritaire.)*

---

## Générer et tester le projet sur macOS
```bash
brew install xcodegen
xcodegen generate
open SafeTrack.xcodeproj
```

Pour lancer les tests unitaires en ligne de commande sur macOS :
```bash
xcodebuild test \
  -project SafeTrack.xcodeproj \
  -scheme SafeTrack \
  -destination 'platform=iOS Simulator,name=iPhone 15' \
  CODE_SIGNING_ALLOWED=NO
```

## Compilation automatique depuis Windows via GitHub Actions
1. Initialisez le dépôt Git et poussez sur GitHub (`main`).
2. Le workflow `.github/workflows/ios-ci.yml` installe XcodeGen, génère `SafeTrack.xcodeproj`, exécute `SafeTrackTests` sur simulateur iOS et produit l'artefact `SafeTrack-unsigned.ipa`.
3. Pour distribuer directement sur l'iPhone de votre ami sans Mac de son côté : utilisez **TestFlight** (compte Apple Developer 99 $/an) ou un utilitaire de signature/sideloading (Sideloadly / AltStore) à partir de l'artefact ou d'un Mac.
