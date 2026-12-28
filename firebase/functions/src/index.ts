import * as admin from "firebase-admin";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import { onDocumentCreated, onDocumentUpdated } from "firebase-functions/v2/firestore";
import {
  buildSafeEmergencyNotificationPayload,
  isValidEmail,
  sanitizeLabel,
} from "./validators";

admin.initializeApp();
const db = getFirestore();

async function logSecurityEvent(
  action: string,
  actorUid: string,
  metadata: Record<string, unknown>
): Promise<void> {
  await db.collection("securityLogs").add({
    action,
    actorUid,
    metadata,
    createdAt: FieldValue.serverTimestamp(),
  });
}

/**
 * Invite un proche par e-mail sans exposer la collection `users` en lecture publique.
 */
export const inviteEmergencyContact = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentification requise.");
  }

  const fromUserId = request.auth.uid;
  const targetEmail = request.data?.targetEmail;
  const relationLabel = sanitizeLabel(request.data?.relationLabel);

  if (!isValidEmail(targetEmail)) {
    throw new HttpsError("invalid-argument", "Adresse e-mail invalide.");
  }

  let targetUserRecord: admin.auth.UserRecord;
  try {
    targetUserRecord = await admin.auth().getUserByEmail(targetEmail.trim().toLowerCase());
  } catch {
    throw new HttpsError(
      "not-found",
      "Aucun compte SafeTrack trouvé pour cette adresse e-mail."
    );
  }

  if (targetUserRecord.uid === fromUserId) {
    throw new HttpsError(
      "invalid-argument",
      "Vous ne pouvez pas vous ajouter vous-même comme proche."
    );
  }

  const fromUserSnap = await db.collection("users").doc(fromUserId).get();
  const fromDisplayName =
    (fromUserSnap.data()?.displayName as string | undefined) ?? "Utilisateur SafeTrack";

  const inviteId = `${fromUserId}_${targetUserRecord.uid}`;
  await db.collection("contactInvites").doc(inviteId).set({
    inviteId,
    fromUserId,
    fromDisplayName,
    toUserId: targetUserRecord.uid,
    toDisplayName: targetUserRecord.displayName ?? targetEmail.trim().toLowerCase(),
    relationLabel,
    status: "pending",
    createdAt: FieldValue.serverTimestamp(),
  });

  await logSecurityEvent("contact_invite_created", fromUserId, {
    targetUserId: targetUserRecord.uid,
  });

  return { inviteId, status: "pending" };
});

/**
 * Permet au proche invité d'accepter ou refuser la relation d'urgence.
 */
export const respondToContactInvite = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentification requise.");
  }

  const responderUid = request.auth.uid;
  const inviteId = request.data?.inviteId;
  const accept = Boolean(request.data?.accept);

  if (typeof inviteId !== "string" || !inviteId) {
    throw new HttpsError("invalid-argument", "Identifiant d'invitation invalide.");
  }

  const inviteRef = db.collection("contactInvites").doc(inviteId);
  const inviteSnap = await inviteRef.get();
  if (!inviteSnap.exists) {
    throw new HttpsError("not-found", "Invitation introuvable.");
  }

  const invite = inviteSnap.data()!;
  if (invite.toUserId !== responderUid) {
    throw new HttpsError("permission-denied", "Action non autorisée.");
  }

  const fromUserId = invite.fromUserId as string;
  const ownerRef = db.collection("users").doc(fromUserId);
  const responderRef = db.collection("users").doc(responderUid);

  if (accept) {
    const responderSnap = await responderRef.get();
    const responderName =
      (responderSnap.data()?.displayName as string | undefined) ??
      (invite.toDisplayName as string | undefined) ??
      "Proche";

    await db.runTransaction(async (tx) => {
      tx.update(inviteRef, {
        status: "accepted",
        respondedAt: FieldValue.serverTimestamp(),
      });
      tx.update(ownerRef, {
        emergencyContactIds: FieldValue.arrayUnion(responderUid),
        emergencyContacts: FieldValue.arrayUnion({
          contactId: responderUid,
          displayName: responderName,
          relationLabel: invite.relationLabel ?? "Proche",
          isAccepted: true,
          addedAt: new Date(),
        }),
      });
      tx.set(
        responderRef,
        {
          monitoredUserIds: FieldValue.arrayUnion(fromUserId),
        },
        { merge: true }
      );
    });
  } else {
    await inviteRef.update({
      status: "declined",
      respondedAt: FieldValue.serverTimestamp(),
    });
  }

  await logSecurityEvent(
    accept ? "contact_invite_accepted" : "contact_invite_declined",
    responderUid,
    { fromUserId, inviteId }
  );

  return { status: accept ? "accepted" : "declined" };
});

/**
 * Révoque immédiatement l'accès d'un proche aux coordonnées et alertes.
 */
export const revokeEmergencyContact = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentification requise.");
  }

  const ownerUid = request.auth.uid;
  const contactUserId = request.data?.contactUserId;
  if (typeof contactUserId !== "string" || !contactUserId) {
    throw new HttpsError("invalid-argument", "Contact invalide.");
  }

  const ownerRef = db.collection("users").doc(ownerUid);
  const contactRef = db.collection("users").doc(contactUserId);

  await db.runTransaction(async (tx) => {
    const ownerSnap = await tx.get(ownerRef);
    const existingContacts =
      (ownerSnap.data()?.emergencyContacts as Array<{ contactId: string }> | undefined) ?? [];
    const filteredContacts = existingContacts.filter(
      (c) => c.contactId !== contactUserId
    );

    tx.update(ownerRef, {
      emergencyContactIds: FieldValue.arrayRemove(contactUserId),
      emergencyContacts: filteredContacts,
    });
    tx.set(
      contactRef,
      {
        monitoredUserIds: FieldValue.arrayRemove(ownerUid),
      },
      { merge: true }
    );
  });

  await logSecurityEvent("contact_access_revoked", ownerUid, { contactUserId });
  return { revoked: true };
});

/**
 * Envoie une notification push FCM/APNs aux proches autorisés lors d'une nouvelle alerte.
 */
export const onEmergencyCreated = onDocumentCreated(
  "emergencies/{eventId}",
  async (event) => {
    const data = event.data?.data();
    if (!data) return;

    const ownerUserId = data.userId as string;
    const eventType = (data.eventType as string | undefined) ?? "manual_sos";

    const ownerSnap = await db.collection("users").doc(ownerUserId).get();
    const contactIds = (ownerSnap.data()?.emergencyContactIds as string[] | undefined) ?? [];
    if (contactIds.length === 0) {
      await logSecurityEvent("emergency_no_contacts", ownerUserId, {
        eventId: event.params.eventId,
      });
      return;
    }

    const tokenDocs = await Promise.all(
      contactIds.map((uid) =>
        db.collection("users").doc(uid).collection("private").doc("push").get()
      )
    );

    const tokens = tokenDocs
      .map((snap) => snap.data()?.fcmToken as string | undefined)
      .filter((token): token is string => Boolean(token));

    if (tokens.length === 0) {
      await logSecurityEvent("emergency_no_fcm_tokens", ownerUserId, {
        eventId: event.params.eventId,
      });
      return;
    }

    const payload = buildSafeEmergencyNotificationPayload(eventType);

    const response = await admin.messaging().sendEachForMulticast({
      tokens,
      notification: {
        title: payload.title,
        body: payload.body,
      },
      data: {
        eventId: event.params.eventId,
        userId: ownerUserId,
        eventType,
      },
      apns: {
        payload: {
          aps: {
            sound: "default",
          },
        },
      },
    });

    await logSecurityEvent("emergency_push_dispatched", ownerUserId, {
      eventId: event.params.eventId,
      successCount: response.successCount,
      failureCount: response.failureCount,
    });
  }
);

/**
 * Journalise l'accusé de réception par un proche.
 */
export const onEmergencyUpdated = onDocumentUpdated(
  "emergencies/{eventId}",
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after) return;

    if (!before.acknowledged && after.acknowledged && after.acknowledgedBy) {
      await logSecurityEvent("emergency_acknowledged", after.acknowledgedBy as string, {
        eventId: event.params.eventId,
        ownerUserId: after.userId,
      });
    }
  }
);
