/**
 * Import function triggers from their respective submodules:
 *
 * const {onCall} = require("firebase-functions/v2/https");
 * const {onDocumentWritten} = require("firebase-functions/v2/firestore");
 *
 * See a full list of supported triggers at https://firebase.google.com/docs/functions
 */

const {setGlobalOptions} = require("firebase-functions");
const {onDocumentCreated, onDocumentUpdated, onDocumentWritten} = require("firebase-functions/v2/firestore");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const logger = require("firebase-functions/logger");
const admin = require("firebase-admin");
const https = require("https");
const querystring = require("querystring");

admin.initializeApp();
const db = admin.firestore();

// For cost control, you can set the maximum number of containers that can be
// running at the same time. This helps mitigate the impact of unexpected
// traffic spikes by instead downgrading performance. This limit is a
// per-function limit. You can override the limit for each function using the
// `maxInstances` option in the function's options, e.g.
// `onRequest({ maxInstances: 5 }, (req, res) => { ... })`.
// NOTE: setGlobalOptions does not apply to functions using the v1 API. V1
// functions should each use functions.runWith({ maxInstances: 10 }) instead.
// In the v1 API, each function can only serve one request per container, so
// this will be the maximum concurrent request count.
setGlobalOptions({ maxInstances: 10 });

// Create and deploy your first functions
// https://firebase.google.com/docs/functions/get-started

// exports.helloWorld = onRequest((request, response) => {
//   logger.info("Hello logs!", {structuredData: true});
//   response.send("Hello from Firebase!");
// });

function cleanData(data) {
  const result = {};
  for (const [key, value] of Object.entries(data || {})) {
    if (value === undefined || value === null) continue;
    result[key] = String(value);
  }
  return result;
}

async function requireAdmin(request) {
  if (!request.auth || !request.auth.uid) {
    throw new HttpsError("unauthenticated", "Oturum acmaniz gerekiyor.");
  }

  const token = request.auth.token || {};
  const tokenRole = String(token.role || token.rol || token.userRole || "")
      .toLocaleLowerCase("tr-TR")
      .trim();
  const hasAdminClaim = token.admin === true ||
    token.isAdmin === true ||
    tokenRole === "admin" ||
    tokenRole === "yonetici" ||
    tokenRole === "yönetici";
  if (hasAdminClaim) return;

  const adminDoc = await db.collection("customers").doc(request.auth.uid).get();
  const data = adminDoc.exists ? adminDoc.data() || {} : {};
  const role = String(
      data.role || data.rol || data.userRole || data.accountRole || "",
  ).toLocaleLowerCase("tr-TR").trim();
  const isAdmin = role === "admin" ||
    role === "yonetici" ||
    role === "yönetici" ||
    data.isAdmin === true ||
    data.admin === true;
  if (!isAdmin) {
    throw new HttpsError("permission-denied", "Yonetici yetkisi gerekiyor.");
  }
}

async function sendToUserOrTopic(userId, topic, message) {
  const tokens = new Set();
  const collections = ["customers", "sellers", "markets"];
  for (const col of collections) {
    try {
      const snap = await db.collection(col).doc(userId).get();
      if (snap.exists) {
        const t = String(snap.get("fcmToken") || "").trim();
        if (t) tokens.add(t);
      }
    } catch (_) {}
  }

  let sentId = null;
  for (const token of tokens) {
    try {
      sentId = await admin.messaging().send({...message, token});
    } catch (error) {
      const errCode = error && error.code ? String(error.code) : "";
      logger.warn("Direct token delivery failed", {
        userId,
        code: errCode,
      });
      if (errCode === "messaging/registration-token-not-registered" ||
          errCode === "messaging/invalid-registration-token") {
        for (const col of collections) {
          try {
            const s = await db.collection(col).doc(userId).get();
            if (s.exists && String(s.get("fcmToken") || "").trim() === token) {
              await db.collection(col).doc(userId).update({
                fcmToken: admin.firestore.FieldValue.delete(),
              });
            }
          } catch (_) {}
        }
      }
    }
  }
  if (sentId) return sentId;
  return admin.messaging().send({...message, topic});
}

exports.adminCreateUser = onCall(async (request) => {
  await requireAdmin(request);
  const data = request.data || {};
  const email = String(data.email || "").trim().toLowerCase();
  const password = String(data.password || "");
  const displayName = String(data.displayName || "").trim();
  const role = String(data.role || "customer");
  if (!email || password.length < 6 || !displayName) {
    throw new HttpsError("invalid-argument", "Ad, e-posta ve en az 6 karakter sifre zorunludur.");
  }

  const user = await admin.auth().createUser({email, password, displayName});
  await db.collection("customers").doc(user.uid).set({
    fullname: displayName,
    email,
    role,
    isApproved: role === "satici" || role === "admin",
    sellerApproved: role === "satici",
    sellerStatus: role === "satici" ? "approved" : "",
    authType: "admin_created",
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    createdBy: request.auth.uid,
  }, {merge: true});
  return {uid: user.uid};
});

// Toplam Firebase Auth kullanıcı sayısını döndürür
exports.adminGetUserCount = onCall(async (request) => {
  await requireAdmin(request);
  let count = 0;
  let pageToken;
  do {
    const result = await admin.auth().listUsers(1000, pageToken);
    count += result.users.length;
    pageToken = result.pageToken;
  } while (pageToken);
  return {count};
});

// Tek kullanıcının Firebase Auth kaydını döndürür
exports.adminGetAuthUser = onCall(async (request) => {
  await requireAdmin(request);
  const uid = String((request.data || {}).uid || "");
  if (!uid) throw new HttpsError("invalid-argument", "uid gereklidir.");
  const user = await admin.auth().getUser(uid);
  return {
    uid: user.uid,
    email: user.email || "",
    emailVerified: user.emailVerified,
    phoneNumber: user.phoneNumber || "",
    displayName: user.displayName || "",
    photoURL: user.photoURL || "",
    disabled: user.disabled,
    creationTime: user.metadata.creationTime || "",
    lastSignInTime: user.metadata.lastSignInTime || "",
    providers: (user.providerData || []).map((p) => ({
      providerId: p.providerId,
      email: p.email || "",
      phoneNumber: p.phoneNumber || "",
      displayName: p.displayName || "",
    })),
  };
});

// Tüm Firebase Auth kullanıcılarını listeler (Auth + Firestore merge için)
exports.adminListUsers = onCall({timeoutSeconds: 120, memory: "512MiB"}, async (request) => {
  await requireAdmin(request);
  const users = [];
  let pageToken;
  do {
    const result = await admin.auth().listUsers(1000, pageToken);
    for (const user of result.users) {
      users.push({
        uid: user.uid,
        email: user.email || "",
        phoneNumber: user.phoneNumber || "",
        displayName: user.displayName || "",
        photoURL: user.photoURL || "",
        disabled: user.disabled,
        creationTime: user.metadata.creationTime || "",
        lastSignInTime: user.metadata.lastSignInTime || "",
        providers: (user.providerData || []).map((p) => p.providerId),
      });
    }
    pageToken = result.pageToken;
  } while (pageToken);
  return {users};
});

// Kullanıcı telefon ve profil (isim/soyisim) bilgilerini güvenle kaydeder.
// GÜVENLİK: `phoneVerified: true` bayrağı YALNIZCA Firebase Auth üzerinde gerçek SMS
// doğrulaması tamamlanmış (authUser.phoneNumber dolu) hesaplara verilir.
exports.savePhoneAndProfile = onCall({cors: true}, async (request) => {
  if (!request.auth || !request.auth.uid) {
    throw new HttpsError("unauthenticated", "Oturum açmanız gerekiyor.");
  }
  const uid = request.auth.uid;
  const data = request.data || {};
  const fullname = String(data.fullname || data.fullName || data.name || "").trim();

  let authUser;
  try {
    authUser = await admin.auth().getUser(uid);
  } catch (e) {
    throw new HttpsError("not-found", "Kullanıcı hesabı bulunamadı.");
  }

  let verifiedAuthPhone = String(authUser.phoneNumber || "").trim();
  if (!verifiedAuthPhone && Array.isArray(authUser.providerData)) {
    const phoneProv = authUser.providerData.find((p) => p && p.providerId === "phone" && p.phoneNumber);
    if (phoneProv) {
      verifiedAuthPhone = String(phoneProv.phoneNumber || "").trim();
    }
  }
  const isActuallyPhoneVerified = verifiedAuthPhone.length >= 8;

  // 1) Firebase Auth displayName güncelle
  if (fullname) {
    try {
      await admin.auth().updateUser(uid, { displayName: fullname });
    } catch (e) {
      logger.warn("Auth displayName güncelleme uyarısı:", e.message);
    }
  }

  // 2) Firestore customers dökümanını Admin SDK ile kaydet
  const docRef = db.collection("customers").doc(uid);
  const snap = await docRef.get();

  const updateData = {
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };

  if (isActuallyPhoneVerified) {
    updateData.phoneVerified = true;
    updateData.isPhoneVerified = true;
    updateData.phoneVerifiedAt = admin.firestore.FieldValue.serverTimestamp();
    updateData.phone = verifiedAuthPhone;
    updateData.phoneNumber = verifiedAuthPhone;
  }

  if (fullname) {
    updateData.fullname = fullname;
    updateData.fullName = fullname;
    updateData.name = fullname;
  }

  if (!snap.exists) {
    updateData.email = authUser.email || "";
    updateData.role = "customer";
    updateData.isApproved = false;
    updateData.createdAt = admin.firestore.FieldValue.serverTimestamp();
    await docRef.set(updateData);
  } else {
    await docRef.set(updateData, { merge: true });
  }

  if (!isActuallyPhoneVerified) {
    return {
      success: false,
      phoneVerified: false,
      reason: "phone_not_verified_in_auth",
    };
  }

  return { success: true, phoneVerified: true, phone: verifiedAuthPhone };
});


async function purgeUserAccount(uid) {
  const customerRef = db.collection("customers").doc(uid);
  const customerSnap = await customerRef.get();
  const userEmail = customerSnap.exists
    ? String(customerSnap.get("email") || "").trim().toLowerCase()
    : "";
  const deletedPaths = new Set();
  const storagePaths = new Set();

  function collectStoragePaths(value) {
    if (Array.isArray(value)) {
      value.forEach(collectStoragePaths);
      return;
    }
    if (value && typeof value === "object") {
      Object.values(value).forEach(collectStoragePaths);
      return;
    }
    if (typeof value !== "string") return;
    const match = value.match(/\/o\/([^?]+)/);
    if (match) storagePaths.add(decodeURIComponent(match[1]));
  }

  async function deleteSnapshot(snapshot) {
    for (const doc of snapshot.docs) {
      if (deletedPaths.has(doc.ref.path)) continue;
      deletedPaths.add(doc.ref.path);
      collectStoragePaths(doc.data());
      await db.recursiveDelete(doc.ref);
    }
  }

  async function deleteWhere(collection, field, value) {
    if (!value) return;
    try {
      await deleteSnapshot(
          await db.collection(collection).where(field, "==", value).get(),
      );
    } catch (error) {
      logger.warn("User data cleanup query skipped", {uid, collection, field, error});
    }
  }

  const ownershipQueries = [
    ["products", "vendorId"], ["products", "sellerId"],
    ["orders", "customerId"], ["orders", "sellerId"],
    ["classified_ads", "ownerId"], ["classified_ads", "sellerId"],
    ["job_postings", "ownerId"], ["job_ads", "ownerId"],
    ["group_posts", "authorId"], ["group_posts", "userId"], ["group_posts", "uid"],
    ["reviews", "userId"], ["reviews", "reviewerId"],
    ["seller_reviews", "reviewerId"], ["seller_reviews", "sellerId"],
    ["businesses", "editorId"], ["businesses", "ownerId"], ["businesses", "userId"], ["businesses", "uid"],
    ["business_claims", "userId"], ["business_claims", "claimedBy"],
    ["complaints", "uid"], ["complaints", "userId"],
    ["requests_complaints", "userId"], ["requests_complaints", "uid"],
    ["phone_verification_requests", "uid"],
    ["corporate_seller_applications", "userId"],
    ["notifications", "to"], ["notifications", "from"],
    ["seller_order_push_requests", "sellerId"],
    ["customer_order_push_requests", "customerId"],
    ["user_notification_requests", "targetUid"],
    ["cek_gonder_reports", "uid"],
    ["market_products", "ownerId"], ["market_products", "sellerId"], ["market_products", "marketId"],
    ["market_reviews", "reviewerId"], ["market_reviews", "marketId"],
    ["ad_package_requests", "userId"],
    ["couriers", "sellerId"],
    ["votes", "userId"],
    ["posts", "authorId"], ["posts", "userId"],
    ["campaigns", "sellerId"], ["campaigns", "vendorId"],
  ];

  for (const [collection, field] of ownershipQueries) {
    await deleteWhere(collection, field, uid);
  }
  for (const field of ["authorId", "userId", "uid", "reviewerId"]) {
    try {
      await deleteSnapshot(
          await db.collectionGroup("comments").where(field, "==", uid).get(),
      );
    } catch (error) {
      logger.warn("Comment cleanup query skipped", {uid, field, error});
    }
  }
  await deleteWhere("dernekler", "applicantId", uid);
  if (userEmail) await deleteWhere("dernekler", "adminEmail", userEmail);

  for (const rootCollection of ["customers", "sellers", "markets", "admin_tokens"]) {
    const ref = db.collection(rootCollection).doc(uid);
    const snap = await ref.get();
    if (!snap.exists) continue;
    collectStoragePaths(snap.data());
    await db.recursiveDelete(ref);
    deletedPaths.add(ref.path);
  }

  const bucket = admin.storage().bucket();
  for (const prefix of [
    `profile_images/${uid}`, `user-images/${uid}`,
    `products/${uid}_`, `store_covers/${uid}_`,
  ]) {
    try {
      const [files] = await bucket.getFiles({prefix});
      files.forEach((file) => storagePaths.add(file.name));
    } catch (error) {
      logger.warn("Storage list skipped", {uid, prefix, error});
    }
  }
  let deletedFiles = 0;
  for (const path of storagePaths) {
    try {
      await bucket.file(path).delete({ignoreNotFound: true});
      deletedFiles++;
    } catch (error) {
      logger.warn("User storage file could not be deleted", {uid, path, error});
    }
  }
  try {
    await admin.auth().deleteUser(uid);
  } catch (error) {
    if (!error || error.code !== "auth/user-not-found") throw error;
  }
  return {deleted: true, deletedDocuments: deletedPaths.size, deletedFiles};
}

exports.adminDeleteUser = onCall({timeoutSeconds: 540, memory: "1GiB"}, async (request) => {
  await requireAdmin(request);
  const uid = String((request.data || {}).uid || "");
  if (!uid || uid === request.auth.uid) {
    throw new HttpsError("invalid-argument", "Bu kullanici silinemez.");
  }
  return await purgeUserAccount(uid);
});

exports.deleteMyAccount = onCall({timeoutSeconds: 300, memory: "1GiB", cors: true}, async (request) => {
  if (!request.auth || !request.auth.uid) {
    throw new HttpsError("unauthenticated", "Hesap silmek icin giris yapmalisiniz.");
  }
  const uid = request.auth.uid;
  logger.info("Self account deletion requested", {uid});
  return await purgeUserAccount(uid);
});

exports.sendTopicNotification = onDocumentCreated(
    {document: "notification_send_requests/{requestId}", region: "europe-west1"},
    async (event) => {
      const snap = event.data;
      if (!snap) return;

      const request = snap.data() || {};
      const notificationId = request.notificationId || "";
      const topic = request.topic || "pazarcik_duyuru";
      const appNotificationRef = notificationId
        ? db.collection("app_notifications").doc(notificationId)
        : null;

      try {
        await snap.ref.set({
          status: "sending",
          startedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});

        if (appNotificationRef) {
          await appNotificationRef.set({
            pushStatus: "sending",
            pushStartedAt: admin.firestore.FieldValue.serverTimestamp(),
          }, {merge: true});
        }

        const data = cleanData({
          click_action: "FLUTTER_NOTIFICATION_CLICK",
          notificationId,
          type: request.type || "Duyuru",
          targetType: request.targetType || "none",
          targetId: request.targetId || "",
          targetLabel: request.targetLabel || "",
          targetExtraId: request.targetExtraId || "",
          targetCollection: request.targetCollection || "",
          linkUrl: request.linkUrl || "",
          url: request.linkUrl || "",
          imageUrl: request.imageUrl || "",
          image: request.imageUrl || "",
        });

        const basePayload = {
          notification: {
            title: request.title || "Pazarcik Portal",
            body: request.body || "",
            ...(request.imageUrl ? {imageUrl: request.imageUrl} : {}),
          },
          data,
          android: {
            priority: "high",
            notification: {
              channelId: "pazarcik_main_channel_v5",
              sound: "default",
              ...(request.imageUrl ? {imageUrl: request.imageUrl} : {}),
            },
          },
          apns: {
            headers: {
              "apns-priority": "10",
            },
            payload: {
              aps: {
                sound: "default",
                badge: 1,
                "mutable-content": 1,
              },
            },
          },
          webpush: {
            notification: {
              title: request.title || "Pazarcik Portal",
              body: request.body || "",
              icon: "/icons/Icon-192.png",
              ...(request.imageUrl ? {image: request.imageUrl} : {}),
            },
          },
        };

        // 1) Topic abonelerine gonder (Android / iOS)
        let topicMessageId = "";
        try {
          topicMessageId = await admin.messaging().send({
            topic,
            ...basePayload,
          });
        } catch (topicErr) {
          logger.warn("Topic send warning", {topic, message: topicErr && topicErr.message});
        }

        // 2) Dogrudan fcmToken sahibi tum kayitli kullanicilara da multicast gonder
        // (Web kullanicilari topic desteklemez, ayrica mobil topic aboneligi dusmus cihazlara kesin ulasir!)
        let directTokenCount = 0;
        let directSuccessCount = 0;
        let directFailureCount = 0;
        if (topic === "pazarcik_duyuru" || topic === "all_users") {
          const tokenOwnerMap = new Map();
          const customersSnap = await db.collection("customers").select("fcmToken", "notifPermissionStatus").get();
          for (const cDoc of customersSnap.docs) {
            const tk = String(cDoc.get("fcmToken") || "").trim();
            if (tk && tk.length > 20 && !tokenOwnerMap.has(tk)) {
              tokenOwnerMap.set(tk, cDoc.id);
            }
          }
          const allTokens = Array.from(tokenOwnerMap.keys());
          directTokenCount = allTokens.length;

          const chunkSize = 500;
          for (let i = 0; i < allTokens.length; i += chunkSize) {
            const chunk = allTokens.slice(i, i + chunkSize);
            try {
              const multiResp = await admin.messaging().sendEachForMulticast({
                tokens: chunk,
                ...basePayload,
              });
              directSuccessCount += multiResp.successCount;
              directFailureCount += multiResp.failureCount;

              // Gecersiz / silinmis uygulama tokenlarini temizle
              const staleUpdates = [];
              multiResp.responses.forEach((r, idx) => {
                if (!r.success && r.error) {
                  const code = String(r.error.code || "");
                  if (code === "messaging/registration-token-not-registered" ||
                      code === "messaging/invalid-registration-token") {
                    const ownerUid = tokenOwnerMap.get(chunk[idx]);
                    if (ownerUid) {
                      staleUpdates.push(
                        db.collection("customers").doc(ownerUid).update({
                          fcmToken: admin.firestore.FieldValue.delete(),
                        }).catch(() => null),
                      );
                    }
                  }
                }
              });
              if (staleUpdates.length > 0) {
                await Promise.all(staleUpdates);
              }
            } catch (multiErr) {
              logger.warn("Multicast chunk error", {message: multiErr && multiErr.message});
            }
          }
        }

        if (!topicMessageId && directSuccessCount === 0 && directTokenCount > 0) {
          throw new Error("Ne topic ne de dogrudan token uzerinden bildirim iletilebildi.");
        }

        await snap.ref.set({
          status: "sent",
          messageId: topicMessageId || `multicast:${directSuccessCount}`,
          directTokenCount,
          directSuccessCount,
          directFailureCount,
          sentAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});

        if (appNotificationRef) {
          await appNotificationRef.set({
            pushStatus: "sent",
            directTokenCount,
            directSuccessCount,
            directFailureCount,
            sentAt: admin.firestore.FieldValue.serverTimestamp(),
          }, {merge: true});
        }
      } catch (error) {
        logger.error("Topic notification failed", error);
        const errorMessage = error && error.message ? error.message : String(error);

        await snap.ref.set({
          status: "failed",
          error: errorMessage,
          failedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});

        if (appNotificationRef) {
          await appNotificationRef.set({
            pushStatus: "failed",
            pushError: errorMessage,
            failedAt: admin.firestore.FieldValue.serverTimestamp(),
          }, {merge: true});
        }
      }
    },
);

exports.sendAdminNotification = onDocumentCreated(
    "admin_notification_requests/{requestId}",
    async (event) => {
      const snap = event.data;
      if (!snap) return;

      const request = snap.data() || {};

      try {
        await snap.ref.set({
          status: "sending",
          startedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});

        const tokenSnap = await db.collection("admin_tokens").get();
        const tokens = tokenSnap.docs
            .map((doc) => doc.get("token"))
            .filter((token) => typeof token === "string" && token.length > 0);

        const baseMessage = {
          notification: {
            title: request.title || "Yonetici bildirimi",
            body: request.body || "",
          },
          data: cleanData({
            type: request.type || "general",
            docId: request.docId || "",
            ...(request.extra || {}),
          }),
          android: {
            priority: "high",
            notification: {
              channelId: "pazarcik_main_channel_v5",
              sound: "default",
            },
          },
          apns: {
            payload: {
              aps: {
                sound: "default",
                badge: 1,
              },
            },
          },
        };

        let response = {successCount: 0, failureCount: 0};
        let topicFallback = false;

        if (tokens.length > 0) {
          response = await admin.messaging().sendEachForMulticast({
            tokens,
            ...baseMessage,
          });
        }

        if (tokens.length === 0 || response.successCount === 0) {
          await admin.messaging().send({
            topic: "portal_admins",
            ...baseMessage,
          });
          topicFallback = true;
        }

        await db.collection("admin_notifications_log").add({
          title: request.title || "",
          body: request.body || "",
          type: request.type || "general",
          docId: request.docId || "",
          sentAt: admin.firestore.FieldValue.serverTimestamp(),
          tokenCount: tokens.length,
          successCount: response.successCount,
          failureCount: response.failureCount,
          topicFallback,
        });

        await snap.ref.set({
          status: "sent",
          tokenCount: tokens.length,
          successCount: response.successCount,
          failureCount: response.failureCount,
          topicFallback,
          sentAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});
      } catch (error) {
        logger.error("Admin notification failed", error);
        await snap.ref.set({
          status: "failed",
          error: error && error.message ? error.message : String(error),
          failedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});
      }
    },
);

function orderStatusText(status) {
  if (status === "Sipariş Onaylandı" || status === "SipariÅŸ OnaylandÄ±") {
    return {
      title: "Siparişiniz Onaylandı",
      body: "Siparişiniz alındı ve hazırlık başlıyor.",
    };
  }
  if (status === "Hazırlanıyor" || status === "HazÄ±rlanÄ±yor") {
    return {
      title: "Siparişiniz Hazırlanıyor",
      body: "Lezzetleriniz özenle hazırlanıyor.",
    };
  }
  if (status === "Kapıda" || status === "KapÄ±da") {
    return {
      title: "🔔 Kuryeniz Kapıda!",
      body: "Siparişiniz adresinize ulaştı, lütfen kapıyı açarak teslim alınız.",
    };
  }
  if (status === "Yolda") {
    return {
      title: "🛵 Kurye Yolda",
      body: "Siparişiniz adrese doğru yola çıktı. Canlı takip edebilirsiniz.",
    };
  }
  if (status === "Teslim Edildi") {
    return {
      title: "✅ Teslim Edildi",
      body: "Siparişiniz başarıyla teslim edildi. Afiyet olsun!",
    };
  }
  if (status === "İptal Edildi" || status === "Ä°ptal Edildi") {
    return {
      title: "Sipariş İptal Edildi",
      body: "Siparişiniz iptal edildi.",
    };
  }
  return {
    title: "Sipariş Güncellemesi",
    body: `Sipariş durumunuz: ${status || ""}`,
  };
}

exports.sendCustomerOrderNotification = onDocumentCreated(
    "customer_order_push_requests/{requestId}",
    async (event) => {
      const snap = event.data;
      if (!snap) return;

      const request = snap.data() || {};
      const customerId = request.customerId || "";
      const status = request.status || "";

      try {
        if (!customerId) {
          throw new Error("customerId bos");
        }

        await snap.ref.set({
          statusText: "sending",
          startedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});

        const text = (request.title && request.body) ?
          { title: request.title, body: request.body } :
          orderStatusText(status);
        const response = await sendToUserOrTopic(
            customerId,
            `customer_${customerId}`,
            {
          notification: text,
          data: cleanData({
            type: "order_status",
            status,
            orderId: request.orderId || "",
            targetType: "order_tracking",
            targetId: request.orderId || "",
            click_action: "FLUTTER_NOTIFICATION_CLICK",
          }),
          android: {
            priority: "high",
            notification: {
              channelId: "customer_order_channel_v5",
              sound: "default",
            },
          },
          apns: {
            payload: {
              aps: {
                sound: "default",
                badge: 1,
              },
            },
          },
            },
        );

        await snap.ref.set({
          statusText: "sent",
          messageId: response,
          sentAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});
      } catch (error) {
        logger.error("Customer order notification failed", error);
        await snap.ref.set({
          statusText: "failed",
          error: error && error.message ? error.message : String(error),
          failedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});
      }
    },
);

exports.sendSellerOrderNotification = onDocumentCreated(
    "seller_order_push_requests/{requestId}",
    async (event) => {
      const snap = event.data;
      if (!snap) return;

      const request = snap.data() || {};
      const sellerId = request.sellerId || "";
      const customerName = request.customerName || "Müşteri";
      const amount = Number(request.amount || 0);

      try {
        if (!sellerId) {
          throw new Error("sellerId bos");
        }

        await snap.ref.set({
          status: "sending",
          startedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});

        const response = await sendToUserOrTopic(
            sellerId,
            `seller_${sellerId}`,
            {
          notification: {
            title: "Yeni Sipariş",
            body: `${customerName} - ${amount.toFixed(2)} TL`,
          },
          data: cleanData({
            type: "new_order",
            sellerId,
            customerName,
            amount: amount.toString(),
            click_action: "FLUTTER_NOTIFICATION_CLICK",
          }),
          android: {
            priority: "high",
            ttl: 86400 * 1000,
            notification: {
              channelId: "seller_order_channel_v5",
              sound: "default",
              visibility: "public",
            },
          },
          apns: {
            payload: {
              aps: {
                sound: "default",
                badge: 1,
              },
            },
          },
            },
        );

        await snap.ref.set({
          status: "sent",
          messageId: response,
          sentAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});
      } catch (error) {
        logger.error("Seller order notification failed", error);
        await snap.ref.set({
          status: "failed",
          error: error && error.message ? error.message : String(error),
          failedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});
      }
    },
);

exports.sendUserNotification = onDocumentCreated(
    {document: "user_notification_requests/{requestId}", region: "europe-west1"},
    async (event) => {
      const snap = event.data;
      if (!snap) return;

      const request = snap.data() || {};
      const targetUid = request.targetUid || "";
      const title = request.title || "Yeni Bildirim";
      const body = request.body || "";
      const type = request.type || "general";
      const docId = request.docId || "";

      try {
        if (!targetUid) {
          throw new Error("targetUid bos");
        }

        await snap.ref.set({
          status: "sending",
          startedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});

        const response = await sendToUserOrTopic(
            targetUid,
            `customer_${targetUid}`,
            {
              notification: {
                title,
                body,
              },
              data: cleanData({
                type,
                docId,
                title,
                body,
                message: body,
                click_action: "FLUTTER_NOTIFICATION_CLICK",
                ...(request.data || {}),
              }),
              android: {
                priority: "high",
                notification: {
                  channelId: "pazarcik_main_channel_v5",
                  sound: "default",
                },
              },
              apns: {
                payload: {
                  aps: {
                    sound: "default",
                    badge: 1,
                  },
                },
              },
            },
        );

        await snap.ref.set({
          status: "sent",
          messageId: response,
          sentAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});
      } catch (error) {
        logger.error("User notification failed", error);
        await snap.ref.set({
          status: "failed",
          error: error && error.message ? error.message : String(error),
          failedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});
      }
    },
);

function distanceKm(lat1, lng1, lat2, lng2) {
  const p = Math.PI / 180;
  const a = 0.5 - Math.cos((lat2 - lat1) * p) / 2 +
      Math.cos(lat1 * p) * Math.cos(lat2 * p) *
      (1 - Math.cos((lng2 - lng1) * p)) / 2;
  return 12742 * Math.asin(Math.sqrt(a));
}

function earthquakeDocId(eq) {
  const title = String(eq.title || eq.location || "deprem")
      .toLowerCase()
      .replace(/[^a-z0-9ığüşöçİĞÜŞÖÇ]+/gi, "-")
      .slice(0, 80);
  const date = String(eq.date || "").replace(/[^0-9]/g, "").slice(0, 14);
  const mag = String(eq.mag || eq.magnitude || "").replace(/[^0-9.]/g, "");
  return `${date}-${mag}-${title}`.replace(/-+/g, "-");
}

exports.pollEarthquakes = onSchedule(
    {
      schedule: "every 5 minutes",
      timeZone: "Europe/Istanbul",
      region: "us-central1",
    },
    async () => {
      const pazarcikLat = 37.4878;
      const pazarcikLng = 37.2958;
      const minMagnitude = 3.0;
      const maxDistanceKm = 200;

      const response = await fetch(
          "https://api.orhanaydogdu.com.tr/deprem/kandilli/live",
          {signal: AbortSignal.timeout(15000)},
      );
      if (!response.ok) {
        throw new Error(`Kandilli API hata: ${response.status}`);
      }

      const payload = await response.json();
      const list = payload.result || payload.data || [];

      for (const eq of list.slice(0, 25)) {
        const mag = Number(eq.mag || eq.magnitude || 0);
        const coords = eq.geojson && eq.geojson.coordinates;
        if (!Array.isArray(coords) || coords.length < 2) continue;

        const lng = Number(coords[0]);
        const lat = Number(coords[1]);
        if (!Number.isFinite(lat) || !Number.isFinite(lng)) continue;

        const dist = distanceKm(pazarcikLat, pazarcikLng, lat, lng);
        if (mag < minMagnitude || dist > maxDistanceKm) continue;

        const id = earthquakeDocId(eq);
        const ref = db.collection("earthquake_alerts").doc(id);
        const existing = await ref.get();
        if (existing.exists) continue;

        const title = eq.title || eq.location || "Bölgesel deprem";
        const body =
          `${mag.toFixed(1)} büyüklüğünde deprem - Pazarcık'a yaklaşık ` +
          `${Math.round(dist)} km`;

        await ref.set({
          title,
          magnitude: mag,
          depth: Number(eq.depth || 0),
          date: eq.date || "",
          lat,
          lng,
          distanceKm: Math.round(dist * 10) / 10,
          source: "Kandilli",
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          notified: false,
        });

        const messageId = await admin.messaging().send({
          topic: "earthquake_alerts",
          notification: {
            title: `🌍 Deprem – M${mag.toFixed(1)}`,
            body,
          },
          data: cleanData({
            type: "earthquake",
            earthquakeId: id,
            title,
            magnitude: mag.toString(),
            distanceKm: Math.round(dist).toString(),
            click_action: "FLUTTER_NOTIFICATION_CLICK",
          }),
          android: {
            priority: "high",
            notification: {
              channelId: "earthquake_alert_channel_v1",
              sound: "default",
              priority: "max",
              visibility: "public",
            },
          },
          apns: {
            payload: {
              aps: {
                sound: "default",
                badge: 1,
              },
            },
          },
        });

        await ref.set({
          notified: true,
          messageId,
          notifiedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});
      }
    },
);

// ── İŞKUR PAZARCIK İŞ İLANLARI OTOMATİK SENKRONİZASYONU ───────────────────────
const ISKUR_LOGO_URL = "https://esube.iskur.gov.tr/Assets/img/iskur-kurumsal-logo-bs-production.png";

function fetchIskurInitialPage() {
  return new Promise((resolve, reject) => {
    const req = https.get("https://esube.iskur.gov.tr/Istihdam/AcikIsIlanAra.aspx", {
      timeout: 15000,
      headers: {
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/120.0.0.0 Safari/537.36",
        "Accept-Language": "tr-TR,tr;q=0.9",
      },
    }, (res) => {
      let data = "";
      res.on("data", (chunk) => data += chunk);
      res.on("end", () => {
        const cookies = res.headers["set-cookie"] ?
          res.headers["set-cookie"].map((c) => c.split(";")[0]).join("; ") :
          "";
        const viewStateMatch = data.match(/id="__VIEWSTATE"\s+value="([^"]+)"/);
        const eventValidationMatch = data.match(/id="__EVENTVALIDATION"\s+value="([^"]+)"/);
        const viewStateGeneratorMatch = data.match(/id="__VIEWSTATEGENERATOR"\s+value="([^"]+)"/);

        resolve({
          cookies,
          viewState: viewStateMatch ? viewStateMatch[1] : "",
          eventValidation: eventValidationMatch ? eventValidationMatch[1] : "",
          viewStateGenerator: viewStateGeneratorMatch ? viewStateGeneratorMatch[1] : "",
        });
      });
    });
    req.setTimeout(15000, () => {
      req.destroy(new Error("ISKUR initial page timeout"));
    });
    req.on("error", reject);
  });
}

function fetchPazarcikJobsFromIskur(init) {
  return new Promise((resolve, reject) => {
    const formPayload = {
      "__EVENTTARGET": "ctl04$ctlAcikIsPageCommand$CommandItem_Search",
      "__EVENTARGUMENT": "",
      "__VIEWSTATE": init.viewState,
      "__VIEWSTATEGENERATOR": init.viewStateGenerator,
      "__EVENTVALIDATION": init.eventValidation,
      "ctl04$ctlIl": "46",
      "ctl04$ctlIlce": "463",
      "ctl04$IsyeriTuruRadios": "ozelSektorRadio",
      "ctl04$ctlCalismaSekli": "",
      "ctl04$ctlCalismaPeryodu": "",
      "ctl04$ctlCalismaYeri": "1",
      "ctl04$ctlIlanTarihi": "0",
      "ctl04$ctlOgrenimDurum": "",
    };

    const postBody = querystring.stringify(formPayload);

    const req = https.request({
      hostname: "esube.iskur.gov.tr",
      path: "/Istihdam/AcikIsIlanAra.aspx",
      method: "POST",
      timeout: 15000,
      headers: {
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/120.0.0.0 Safari/537.36",
        "Content-Type": "application/x-www-form-urlencoded",
        "Content-Length": Buffer.byteLength(postBody),
        "Cookie": init.cookies,
        "Referer": "https://esube.iskur.gov.tr/Istihdam/AcikIsIlanAra.aspx",
      },
    }, (res) => {
      let html = "";
      res.on("data", (chunk) => html += chunk);
      res.on("end", () => {
        const regex = /<[^>]+class="[^"]*share-toggle[^"]*"([^>]+)>/gi;
        let match;
        const jobs = [];

        while ((match = regex.exec(html)) !== null) {
          const attrStr = match[1];
          const getAttr = (name) => {
            const m = attrStr.match(new RegExp(`data-${name}='([^']*)'|data-${name}="([^"]*)"`, "i"));
            return m ? (m[1] || m[2]) : "";
          };

          const ilanNo = getAttr("ilanno").trim();
          if (!ilanNo) continue;

          const rawUrl = getAttr("url").trim();
          const cleanUrl = rawUrl.startsWith("http://") ?
            rawUrl.replace("http://", "https://") :
            (rawUrl.startsWith("https://") ? rawUrl : `https://esube.iskur.gov.tr/Istihdam/AcikIsIlanDetay.aspx?uiID=${ilanNo}`);

          const sonTarihStr = getAttr("sontarih").trim();
          let endDate = null;
          if (sonTarihStr) {
            const parts = sonTarihStr.split(".");
            if (parts.length === 3) {
              const day = parseInt(parts[0], 10);
              const month = parseInt(parts[1], 10) - 1;
              const year = parseInt(parts[2], 10);
              endDate = new Date(year, month, day, 23, 59, 59);
            }
          }

          const meslek = getAttr("meslekler").trim() || "Açık İş Pozisyonu";
          const kontenjan = getAttr("acikissayi").trim() || "1";
          const calismaSekli = getAttr("calismasekli").trim() || "Tam Zamanlı";

          jobs.push({
            iskurId: ilanNo,
            title: meslek,
            companyName: "İŞKUR / Pazarcık İşvereni",
            personnelCount: kontenjan,
            employmentType: calismaSekli,
            salary: "İŞKUR / Sektör Standart",
            applicationUrl: cleanUrl,
            applicationStartDate: admin.firestore.Timestamp.now(),
            applicationEndDate: endDate ? admin.firestore.Timestamp.fromDate(endDate) : null,
            description: `Bu ilan Türkiye İş Kurumu (İŞKUR) Pazarcık açık iş ilanları listesinden otomatik olarak aktarılmıştır.\n\n` +
              `• Pozisyon / Meslek: ${meslek}\n` +
              `• Açık Kontenjan: ${kontenjan} Kişi\n` +
              `• Çalışma Şekli: ${calismaSekli}\n` +
              `• Çalışma Yeri: Kahramanmaraş / Pazarcık\n` +
              (sonTarihStr ? `• Son Başvuru Tarihi: ${sonTarihStr}\n\n` : `\n`) +
              `📌 İşverenin unvanını, adresini ve yetkili iletişim bilgilerini görmek ve ilana resmi başvuru yapmak için lütfen aşağıdaki butona dokunarak e-Devlet şifrenizle İŞKUR sistemine giriş yapınız.`,
            images: [ISKUR_LOGO_URL],
            isIskur: true,
            source: "iskur",
            status: "active",
            isHired: false,
            views: 0,
          });
        }

        resolve(jobs);
      });
    }).on("error", reject);

    req.setTimeout(15000, () => {
      req.destroy(new Error("ISKUR POST timeout"));
    });
    req.write(postBody);
    req.end();
  });
}

async function runIskurSync() {
  const init = await fetchIskurInitialPage();
  const jobs = await fetchPazarcikJobsFromIskur(init);
  let addedCount = 0;

  for (const job of jobs) {
    const snap = await db.collection("job_postings")
        .where("iskurId", "==", job.iskurId)
        .limit(1)
        .get();

    if (!snap.empty) continue;

    const newDoc = await db.collection("job_postings").add({
      ...job,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    addedCount++;

    try {
      await db.collection("app_notifications").add({
        title: `🏛️ Yeni İŞKUR İlanı: ${job.title}`,
        body: `Pazarcık için İŞKUR'da yeni ${job.title} ilanı açıldı. Detaylar ve başvuru için dokunun.`,
        type: "job",
        targetType: "job",
        targetId: newDoc.id,
        topic: "is_ilanlari",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      await admin.messaging().send({
        topic: "is_ilanlari",
        notification: {
          title: `🏛️ Yeni İŞKUR İlanı: ${job.title}`,
          body: `Pazarcık için İŞKUR'da yeni personel aranıyor. Başvurmak için dokunun.`,
        },
        data: {
          type: "job",
          targetType: "job",
          targetId: newDoc.id,
          click_action: "FLUTTER_NOTIFICATION_CLICK",
        },
      });
    } catch (notifErr) {
      logger.warn("İŞKUR bildirim uyarısı:", notifErr);
    }
  }

  return { found: jobs.length, added: addedCount };
}

exports.pollIskurJobs = onSchedule(
    {
      schedule: "every 6 hours",
      timeZone: "Europe/Istanbul",
      region: "us-central1",
    },
    async () => {
      const res = await runIskurSync();
      logger.info(`İŞKUR senkronizasyonu tamamlandı: ${res.found} bulundu, ${res.added} yeni eklendi.`);
    },
);

exports.adminSyncIskurJobs = onCall(async (request) => {
  await requireAdmin(request);
  const res = await runIskurSync();
  return res;
});

// ═════════════════════════════════════════════════════════════════════════════
// 🛒 MARKET SİPARİŞİ TESLİMİNDEN 1 SAAT SONRA DEĞERLENDİRME / YORUM BİLDİRİMİ
// ═════════════════════════════════════════════════════════════════════════════
exports.sendMarketReviewReminders = onSchedule(
    {
      schedule: "every 15 minutes",
      timeZone: "Europe/Istanbul",
      region: "us-central1",
    },
    async () => {
      const now = Date.now();
      const oneHourAgo = new Date(now - 60 * 60 * 1000);

      // Yalnızca henüz hatırlatma gönderilmemiş teslim edilmiş market siparişlerini çeker (100 limit darboğazı çözüldü)
      const snap = await db
          .collection("orders")
          .where("reviewReminderPending", "==", true)
          .limit(100)
          .get();

      let sentCount = 0;

      for (const doc of snap.docs) {
        const d = doc.data() || {};
        if (d.orderType !== "market" || d.status !== "Teslim Edildi") {
          await doc.ref.update({reviewReminderPending: false}).catch(() => {});
          continue;
        }
        if (d.reviewNotificationSent === true || d.isReviewed === true) {
          await doc.ref.update({reviewReminderPending: false}).catch(() => {});
          continue;
        }

        const deliveredTs = d.deliveredAt || d.lastUpdate;
        const deliveredDate =
          deliveredTs && typeof deliveredTs.toDate === "function"
            ? deliveredTs.toDate()
            : null;
        if (!deliveredDate || deliveredDate > oneHourAgo) {
          continue;
        }

        const customerId = String(d.customerId || d.userId || "").trim();
        if (!customerId) {
          await doc.ref.update({reviewReminderPending: false}).catch(() => {});
          continue;
        }

        const storeName = String(d.storeName || "Market").trim();
        const orderNumber = String(d.orderNumber || doc.id.slice(0, 6)).trim();
        const title = `⭐ ${storeName} Siparişinizi Değerlendirin!`;
        const body = `#${orderNumber} numaralı market siparişiniz teslim edildi. İsminizi gizleyerek veya baş harflerinizle marketi puanlayın!`;

        try {
          await db.collection("notifications").add({
            to: customerId,
            title,
            message: body,
            orderId: doc.id,
            marketId: String(d.marketId || d.sellerId || ""),
            storeName,
            type: "market_review_reminder",
            isRead: false,
            time: admin.firestore.FieldValue.serverTimestamp(),
          });

          await db.collection("user_notification_requests").add({
            targetUid: customerId,
            title,
            body,
            type: "market_review_reminder",
            orderId: doc.id,
            status: "queued",
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
          });

          await doc.ref.update({
            reviewReminderPending: false,
            reviewNotificationSent: true,
            reviewNotificationSentAt:
              admin.firestore.FieldValue.serverTimestamp(),
          });
          sentCount++;
        } catch (err) {
          logger.warn("Market review reminder error", {
            orderId: doc.id,
            err,
          });
        }
      }

      logger.info(`Market 1-hour review reminders processed: ${sentCount} sent.`);
    },
);

// ═════════════════════════════════════════════════════════════════════════════
// OTOMATİK SESLİ SATICI SİPARİŞ BİLDİRİMİ (Yemek + Market — orders onCreate)
// ═════════════════════════════════════════════════════════════════════════════
exports.onOrderCreatedAutoNotifySeller = onDocumentCreated(
    "orders/{orderId}",
    async (event) => {
      const snap = event.data;
      if (!snap) return;
      const d = snap.data() || {};
      const sellerId = String(d.sellerId || d.vendorId || d.marketId || "").trim();
      if (!sellerId) return;

      const isMarket = d.orderType === "market";
      const customerName = String(d.customerName || "Müşteri");
      const amount = Number(d.totalAmount || d.totalPrice || 0);
      const neighborhood = String(d.neighborhood || "").trim();
      const orderNum = String(d.orderNumber || "").trim();

      // KVKK-uyumlu Market aktif sıra listesini güncelle (müşteriler başka siparişleri okumadan sırasını görür)
      if (isMarket) {
        const marketId = String(d.marketId || sellerId).trim();
        if (marketId) {
          try {
            await db.collection("markets").doc(marketId).set({
              activeQueueIds: admin.firestore.FieldValue.arrayUnion(event.params.orderId),
            }, {merge: true});
          } catch (qErr) {
            logger.warn("Market activeQueueIds add warning", {marketId, qErr});
          }
        }
      }

      const title = isMarket
        ? `🛒 Yeni Market Siparişi${orderNum ? ` (#${orderNum})` : ""}!`
        : "🍽️ Yeni Yemek Siparişi Geldi!";
      const body = `${customerName}${neighborhood ? ` (${neighborhood})` : ""} • ₺${amount.toFixed(2)}`;

      try {
        await sendToUserOrTopic(sellerId, `seller_${sellerId}`, {
          notification: {title, body},
          data: cleanData({
            type: isMarket ? "market_order" : "new_order",
            orderId: event.params.orderId,
            sellerId,
            amount: amount.toFixed(2),
            click_action: "FLUTTER_NOTIFICATION_CLICK",
          }),
          android: {
            priority: "high",
            ttl: 86400 * 1000,
            notification: {
              channelId: "seller_order_channel_v5",
              sound: "default",
              visibility: "public",
            },
          },
          apns: {
            payload: {
              aps: {
                sound: "default",
                badge: 1,
                "content-available": 1,
              },
            },
          },
          webpush: {
            headers: {Urgency: "high"},
            notification: {title, body, icon: "/icons/Icon-192.png"},
          },
        });
      } catch (err) {
        logger.warn("onOrderCreatedAutoNotifySeller failed", {
          orderId: event.params.orderId,
          err,
        });
      }
    },
);

// ═════════════════════════════════════════════════════════════════════════════
// OTOMATİK SESLİ ALICI SİPARİŞ DURUM BİLDİRİMİ (Yemek + Market — orders onUpdate)
// ═════════════════════════════════════════════════════════════════════════════
exports.onOrderStatusChangedAutoNotifyBuyer = onDocumentUpdated(
    "orders/{orderId}",
    async (event) => {
      const before = event.data && event.data.before ? event.data.before.data() : null;
      const after = event.data && event.data.after ? event.data.after.data() : null;
      if (!before || !after) return;

      const prevStatus = String(before.status || "").trim();
      const nextStatus = String(after.status || "").trim();
      if (!nextStatus || prevStatus === nextStatus) return;

      // Market aktif sırasını güncelle & teslim edilen market siparişini 1 saatlik yorum kuyruğuna al
      const isMarket = after.orderType === "market";
      const isTerminal =
        nextStatus === "Teslim Edildi" ||
        nextStatus === "İptal Edildi" ||
        nextStatus === "Reddedildi";
      if (isMarket && isTerminal) {
        const marketId = String(after.marketId || after.sellerId || "").trim();
        if (marketId) {
          try {
            await db.collection("markets").doc(marketId).set({
              activeQueueIds: admin.firestore.FieldValue.arrayRemove(event.params.orderId),
            }, {merge: true});
          } catch (qErr) {
            logger.warn("Market activeQueueIds remove warning", {marketId, qErr});
          }
        }
      }
      if (isMarket &&
          nextStatus === "Teslim Edildi" &&
          after.reviewNotificationSent !== true &&
          after.isReviewed !== true) {
        try {
          await event.data.after.ref.update({
            reviewReminderPending: true,
            ...(after.deliveredAt ? {} : {deliveredAt: admin.firestore.FieldValue.serverTimestamp()}),
          });
        } catch (rErr) {
          logger.warn("reviewReminderPending mark warning", {orderId: event.params.orderId, rErr});
        }
      }

      const customerId = String(after.customerId || after.userId || "").trim();
      if (!customerId) return;

      const storeName = String(
          after.storeName || after.restaurantName || "Pazarcık Esnafı",
      ).trim();
      const baseText = orderStatusText(nextStatus);
      const title = baseText.title;
      const body = `${storeName}: ${baseText.body}`;

      try {
        await sendToUserOrTopic(customerId, `customer_${customerId}`, {
          notification: {title, body},
          data: cleanData({
            type: "order_status",
            status: nextStatus,
            orderId: event.params.orderId,
            orderType: String(after.orderType || "yemek"),
            targetType: "order_tracking",
            targetId: event.params.orderId,
            click_action: "FLUTTER_NOTIFICATION_CLICK",
          }),
          android: {
            priority: "high",
            notification: {
              channelId: "customer_order_channel_v5",
              sound: "default",
              visibility: "public",
            },
          },
          apns: {
            payload: {
              aps: {
                sound: "default",
                badge: 1,
              },
            },
          },
          webpush: {
            headers: {Urgency: "high"},
            notification: {title, body, icon: "/icons/Icon-192.png"},
          },
        });

        await db.collection("notifications").add({
          to: customerId,
          title,
          message: body,
          orderId: event.params.orderId,
          status: nextStatus,
          type: "order_status",
          isRead: false,
          time: admin.firestore.FieldValue.serverTimestamp(),
        });
      } catch (err) {
        logger.warn("onOrderStatusChangedAutoNotifyBuyer failed", {
          orderId: event.params.orderId,
          err,
        });
      }
    },
);



// ═════════════════════════════════════════════════════════════════════════════
// 🏪 KAMUYA AÇIK RESTORAN VİTRİNİ OTOMATİK SENKRONİZASYONU (customers -> sellers)
// KVKK gereği `customers` özel kalır; müşteri ekranları yalnızca `sellers` okur.
// ═════════════════════════════════════════════════════════════════════════════
const PUBLIC_SELLER_FIELDS = [
  "role", "isApproved", "sellerApproved", "sellerStatus", "restaurantStatus",
  "isBlocked", "restaurantName", "storeName", "businessName", "companyName",
  "fullname", "storePhone", "storeAddress", "storeCoverImage", "image",
  "profileImage", "storeDesc", "avgPrepTime", "isStoreOpen", "acceptCash",
  "acceptCard", "acceptOnline", "workingDays", "openTime", "closeTime",
  "deliveryZones", "rating", "reviewCount", "tableServiceEnabled",
];

exports.syncSellerPublicProfile = onDocumentWritten(
    "customers/{userId}",
    async (event) => {
      const after = event.data && event.data.after && event.data.after.exists
        ? event.data.after.data()
        : null;
      const before = event.data && event.data.before && event.data.before.exists
        ? event.data.before.data()
        : null;
      const uid = event.params.userId;

      const wasSeller = before && (
        before.role === "satici" ||
        before.sellerApproved === true ||
        Boolean(before.restaurantStatus)
      );
      const isSeller = after && (
        after.role === "satici" ||
        after.sellerApproved === true ||
        Boolean(after.restaurantStatus)
      );

      if (!wasSeller && !isSeller) return;

      const sellerRef = db.collection("sellers").doc(uid);
      if (!after) {
        await sellerRef.delete().catch(() => {});
        return;
      }

      const payload = {};
      for (const field of PUBLIC_SELLER_FIELDS) {
        if (after[field] !== undefined) {
          payload[field] = after[field];
        }
      }
      payload.updatedAt = admin.firestore.FieldValue.serverTimestamp();
      await sellerRef.set(payload, {merge: true});
    },
);

// ═════════════════════════════════════════════════════════════════════════════
// ⭐ SUNUCU TABANLI OTOMATİK PUAN HESAPLAMA (Yemek & Market Yorumları)
// ═════════════════════════════════════════════════════════════════════════════
exports.recomputeStoreRatingOnReview = onDocumentWritten(
    "reviews/{reviewId}",
    async (event) => {
      const after = event.data && event.data.after && event.data.after.exists
        ? event.data.after.data()
        : null;
      const before = event.data && event.data.before && event.data.before.exists
        ? event.data.before.data()
        : null;
      const storeId = String(
          (after && after.storeId) || (before && before.storeId) || "",
      ).trim();
      if (!storeId) return;

      const snap = await db.collection("reviews")
          .where("storeId", "==", storeId)
          .get();
      let sum = 0;
      let count = 0;
      for (const doc of snap.docs) {
        const d = doc.data() || {};
        if (d.parentId) continue;
        const r = Number(d.rating);
        if (Number.isFinite(r) && r >= 1 && r <= 5) {
          sum += r;
          count++;
        }
      }
      const avg = count > 0 ? Math.round((sum / count) * 10) / 10 : 0;
      const ratingUpdate = {rating: avg, reviewCount: count};
      await Promise.all([
        db.collection("sellers").doc(storeId).set(ratingUpdate, {merge: true}).catch(() => {}),
        db.collection("customers").doc(storeId).set(ratingUpdate, {merge: true}).catch(() => {}),
      ]);
    },
);

exports.recomputeMarketRatingOnReview = onDocumentWritten(
    "market_reviews/{orderId}",
    async (event) => {
      const after = event.data && event.data.after && event.data.after.exists
        ? event.data.after.data()
        : null;
      const before = event.data && event.data.before && event.data.before.exists
        ? event.data.before.data()
        : null;
      const marketId = String(
          (after && after.marketId) || (before && before.marketId) || "",
      ).trim();
      if (!marketId) return;

      const snap = await db.collection("market_reviews")
          .where("marketId", "==", marketId)
          .get();
      let sum = 0;
      let count = 0;
      for (const doc of snap.docs) {
        const r = Number((doc.data() || {}).rating);
        if (Number.isFinite(r) && r >= 1 && r <= 5) {
          sum += r;
          count++;
        }
      }
      const avg = count > 0 ? Math.round((sum / count) * 10) / 10 : 0;
      await db.collection("markets").doc(marketId).set({
        rating: avg,
        reviewCount: count,
      }, {merge: true}).catch(() => {});
    },
);

// ═════════════════════════════════════════════════════════════════════════════
// 🛵 KURYE YETKİ SENKRONİZASYONU (couriers -> sellers & markets courierPhones)
// ═════════════════════════════════════════════════════════════════════════════
function phoneVariants(raw) {
  const digits = String(raw || "").replace(/\D/g, "");
  if (digits.length < 10) return [];
  const last10 = digits.slice(-10);
  return [last10, `0${last10}`, `+90${last10}`, `90${last10}`];
}

exports.syncCourierAuthorization = onDocumentWritten(
    "couriers/{courierId}",
    async (event) => {
      const after = event.data && event.data.after && event.data.after.exists
        ? event.data.after.data()
        : null;
      const before = event.data && event.data.before && event.data.before.exists
        ? event.data.before.data()
        : null;
      const sellerId = String(
          (after && after.sellerId) || (before && before.sellerId) || "",
      ).trim();
      if (!sellerId) return;

      const snap = await db.collection("couriers")
          .where("sellerId", "==", sellerId)
          .where("isActive", "==", true)
          .get();

      const phones = new Set();
      const uids = new Set();
      for (const doc of snap.docs) {
        const d = doc.data() || {};
        for (const v of phoneVariants(d.phone)) phones.add(v);
        if (d.courierUid) uids.add(String(d.courierUid));
      }

      const payload = {
        courierPhones: Array.from(phones),
        courierUids: Array.from(uids),
      };
      const sellerRef = db.collection("sellers").doc(sellerId);
      const marketRef = db.collection("markets").doc(sellerId);
      const [sSnap, mSnap] = await Promise.all([sellerRef.get(), marketRef.get()]);
      if (sSnap.exists) await sellerRef.set(payload, {merge: true});
      if (mSnap.exists) await marketRef.set(payload, {merge: true});
    },
);

// ═════════════════════════════════════════════════════════════════════════════
// 🛒 MARKET SİLME / DURAKLATMA / KAPATMA → ÜRÜNLERE OTOMATİK YANSITMA
// Market silindiğinde tüm `market_products` kayıtları temizlenir; duraklatıldığında
// veya kapandığında tüm ürünlerin `marketActive` / `marketOpen` bayrakları güncellenir.
// ═════════════════════════════════════════════════════════════════════════════
exports.syncMarketLifecycleToProducts = onDocumentWritten(
    "markets/{marketId}",
    async (event) => {
      const marketId = event.params.marketId;
      const before = event.data && event.data.before && event.data.before.exists
        ? event.data.before.data()
        : null;
      const after = event.data && event.data.after && event.data.after.exists
        ? event.data.after.data()
        : null;

      // 1) MARKET SİLİNDİ → TÜM ÜRÜNLERİNİ TAMAMEN SİL
      if (!after) {
        const ownerId = before && before.ownerId ? String(before.ownerId) : "";
        const docMap = new Map();
        const q1 = await db.collection("market_products")
            .where("marketId", "==", marketId).get();
        for (const d of q1.docs) docMap.set(d.id, d.ref);
        if (ownerId && ownerId !== marketId) {
          const q2 = await db.collection("market_products")
              .where("ownerId", "==", ownerId).get();
          for (const d of q2.docs) docMap.set(d.id, d.ref);
        }
        const refs = Array.from(docMap.values());
        for (let i = 0; i < refs.length; i += 400) {
          const batch = db.batch();
          for (const ref of refs.slice(i, i + 400)) batch.delete(ref);
          await batch.commit();
        }
        logger.info("Deleted orphaned market products after market removal", {
          marketId,
          deletedProducts: refs.length,
        });
        return;
      }

      // 2) MARKET DURUMU / AÇIK-KAPALI DEĞİŞTİ → ÜRÜNLERİ GÜNCELLE
      const prevActive = before
        ? (before.status === "active" && before.isApproved !== false)
        : null;
      const nextActive = after.status === "active" && after.isApproved !== false;
      const prevOpen = before ? before.isOpen !== false : null;
      const nextOpen = after.isOpen !== false;

      if (prevActive === nextActive && prevOpen === nextOpen) return;

      const snap = await db.collection("market_products")
          .where("marketId", "==", marketId).get();
      if (snap.empty) return;

      const docs = snap.docs;
      for (let i = 0; i < docs.length; i += 400) {
        const batch = db.batch();
        for (const doc of docs.slice(i, i + 400)) {
          batch.update(doc.ref, {
            marketActive: nextActive,
            marketOpen: nextOpen,
          });
        }
        await batch.commit();
      }
      logger.info("Synced market lifecycle state to products", {
        marketId,
        nextActive,
        nextOpen,
        productCount: docs.length,
      });
    },
);

// ═════════════════════════════════════════════════════════════════════════════
// 📱 SMS ÖNCESİ TELEFON NUMARASI DURUM & ÇAKIŞMA ÖN KONTROLÜ
// 1) Numara zaten kullanıcının kendi Firebase Auth hesabında doğrulanmışsa SMS
//    harcamadan anında Firestore `phoneVerified: true` eşitler.
// 2) Numara başka bir Firebase Auth hesabına kayıtlıysa maskeli bilgi döndürür.
// ═════════════════════════════════════════════════════════════════════════════
function maskEmail(email) {
  const s = String(email || "").trim();
  if (!s.includes("@")) return "";
  const [local, domain] = s.split("@");
  const head = local.slice(0, Math.min(2, local.length));
  return `${head}***@${domain}`;
}

exports.precheckPhoneForVerification = onCall({cors: true}, async (request) => {
  if (!request.auth || !request.auth.uid) {
    throw new HttpsError("unauthenticated", "Oturum açmanız gerekiyor.");
  }
  const uid = request.auth.uid;
  const phone = String((request.data || {}).phone || "").trim();
  if (!phone.startsWith("+") || phone.length < 8) {
    throw new HttpsError("invalid-argument", "Geçersiz E.164 telefon numarası.");
  }

  const me = await admin.auth().getUser(uid);
  if (me.phoneNumber && me.phoneNumber === phone) {
    // Zaten kullanıcının kendi hesabında SMS ile doğrulanmış!
    await db.collection("customers").doc(uid).set({
      phone,
      phoneNumber: phone,
      phoneVerified: true,
      isPhoneVerified: true,
      phoneVerifiedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, {merge: true});
    return {
      status: "already_verified_on_self",
      phone,
    };
  }

  try {
    const existingOwner = await admin.auth().getUserByPhoneNumber(phone);
    if (existingOwner && existingOwner.uid !== uid) {
      const masked = maskEmail(existingOwner.email);
      const providers = (existingOwner.providerData || []).map((p) => p.providerId);
      return {
        status: "used_by_other_account",
        maskedEmail: masked,
        providers,
      };
    }
  } catch (err) {
    if (!err || err.code !== "auth/user-not-found") {
      logger.warn("precheckPhoneForVerification lookup warning", {phone, code: err && err.code});
    }
  }

  return {
    status: "available",
    currentAccountPhone: me.phoneNumber || "",
  };
});

// Bildirim okundugunda app_notifications/{notificationId} uzerindeki readCount sayacini canli gunceller
exports.syncAppNotificationReadCount = onDocumentWritten(
    "app_notifications/{notificationId}/reads/{readerUid}",
    async (event) => {
      const notificationId = event.params.notificationId;
      if (!notificationId) return;
      try {
        const countSnap = await db
            .collection("app_notifications")
            .doc(notificationId)
            .collection("reads")
            .count()
            .get();
        const readCount = (countSnap.data() && countSnap.data().count) || 0;
        await db.collection("app_notifications").doc(notificationId).set({
          readCount,
          lastReadUpdateAt: admin.firestore.FieldValue.serverTimestamp(),
        }, {merge: true});
      } catch (err) {
        logger.warn("syncAppNotificationReadCount warning", {
          notificationId,
          message: err && err.message,
        });
      }
    },
);
