import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

final FlutterLocalNotificationsPlugin notifPlugin =
    FlutterLocalNotificationsPlugin();

const AndroidNotificationChannel smartHomeChannel = AndroidNotificationChannel(
  'smart_home_alert_channel',
  'Peringatan Darurat Smart Home',
  description: 'Notifikasi kebocoran gas dan keamanan pintu tengah malam',
  importance: Importance.max,
  playSound: true,
  enableVibration: true,
);

// Handler wajib di level top-level untuk menerima FCM saat aplikasi ditutup/background
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1. Inisialisasi Firebase & Background Handler
  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  // 2. Buat Channel Notifikasi Android (Wajib sama dengan Edge Function Supabase)
  await notifPlugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(smartHomeChannel);

 const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  await notifPlugin.initialize(
    settings: const InitializationSettings(android: androidInit),
  );

  // 3. Inisialisasi Supabase
  await Supabase.initialize(
    url: 'https://szrrlkhzaqdoigzkufqq.supabase.co/rest/v1/',
    anonKey: '- eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InN6cnJsa2h6YXFkb2lnemt1ZnFxIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY5NTMzNzUsImV4cCI6MjExMjUyOTM3NX0.IiA0S82bt-v5lnCEDkKPt2jULfxIvR0sHlwJ2j88J5c',
  );

  // 4. Daftarkan FCM Token HP ke tabel device_tokens
  await _inisialisasiFcmDanToken();

  runApp(const SmartHomeElderlyApp());
}

Future<void> _inisialisasiFcmDanToken() async {
  final messaging = FirebaseMessaging.instance;

  // Minta izin notifikasi (Android 13+)
  await messaging.requestPermission(
    alert: true,
    badge: true,
    sound: true,
  );

  final supabase = Supabase.instance.client;

  // Simpan token perangkat ke Supabase agar Edge Function bisa mengirim push notif
  try {
    final token = await messaging.getToken();
    if (token != null) {
      await supabase
          .from('device_tokens')
          .upsert({'token': token}, onConflict: 'token');
    }

    messaging.onTokenRefresh.listen((newToken) async {
      await supabase
          .from('device_tokens')
          .upsert({'token': newToken}, onConflict: 'token');
    });
  } catch (e) {
    debugPrint('Gagal menyimpan FCM token: $e');
  }

  // Tampilkan Heads-Up Notification jika peringatan masuk saat aplikasi sedang dibuka
  // Tampilkan Heads-Up Notification jika peringatan masuk saat aplikasi sedang dibuka
  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    final notif = message.notification;
    if (notif != null) {
      notifPlugin.show(
        id: notif.hashCode,
        title: notif.title ?? 'PERINGATAN SMART HOME!',
        body: notif.body ?? 'Terdeteksi kondisi darurat di rumah!',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            smartHomeChannel.id,
            smartHomeChannel.name,
            channelDescription: smartHomeChannel.description,
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
          ),
        ),
      );
    }
  });
}

class SmartHomeElderlyApp extends StatelessWidget {
  const SmartHomeElderlyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Home System for the Elderly',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
        useMaterial3: true,
      ),
      home: const DashboardScreen(),
    );
  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final supabase = Supabase.instance.client;

  late final Stream<List> _stateStream = supabase
      .from('smart_home_esp8266')
      .stream(primaryKey: ['id']).eq('id', 1);

  late final Stream<List> _logsStream = supabase
      .from('alarm_logs')
      .stream(primaryKey: ['id'])
      .order('id', ascending: false)
      .limit(10);

  Future<void> _updateState(Map<String, dynamic> fields) async {
    await supabase.from('smart_home_esp8266').update(fields).eq('id', 1);
  }

  String _formatWaktu(String? isoString) {
    if (isoString == null) return '-';
    final dt = DateTime.tryParse(isoString)?.toLocal();
    if (dt == null) return '-';
    final jam = dt.hour.toString().padLeft(2, '0');
    final menit = dt.minute.toString().padLeft(2, '0');
    final detik = dt.second.toString().padLeft(2, '0');
    return '$jam:$menit:$detik WIB';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F766E),
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SMART HOME SYSTEM FOR THE ELDERLY',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
            ),
            Text(
              'Tim TRIONIX • Monitoring & Kontrol Orang Tua',
              style: TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
      ),
      body: StreamBuilder<List>(
        stream: _stateStream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text('Koneksi Supabase terganggu:\n${snapshot.error}'),
              ),
            );
          }
          if (!snapshot.hasData || snapshot.data!.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          final d = snapshot.data!.first;
          final String jamRtc = d['jam_rtc'] ?? '00:00:00';
          final int gasVal = d['gas_val'] ?? 0;
          final bool bahayaGas = d['bahaya_gas'] ?? false;
          final bool hujan = d['hujan'] ?? false;
          final bool cahayaGelap = d['cahaya_gelap'] ?? false;
          final bool gerakIr = d['gerak_ir'] ?? false;
          final bool modeAuto = d['mode_auto'] ?? true;
          final bool servoAtapTutup = d['servo_atap_tutup'] ?? false;
          final bool relayLampuNyala = d['relay_lampu_nyala'] ?? false;
          final bool pintuTerkunci = d['pintu_terkunci'] ?? false;
          final bool modeAutoKunci = d['mode_auto_kunci'] ?? true;
          final bool simulasiJam22 = d['simulasi_jam_22'] ?? false;

          final bool peringatanIrMalam = gerakIr && simulasiJam22;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // BANNER DARURAT JIKA GAS BOCOR ATAU IR MALAM TERPICU
              if (bahayaGas || peringatanIrMalam)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.red.shade800,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          color: Colors.white, size: 34),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          bahayaGas
                              ? 'DARURAT! Terdeteksi kebocoran gas LPG di dapur (Kadar: $gasVal)!'
                              : 'PERINGATAN MALAM! Sensor IR mendeteksi aktivitas di area pintu!',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // ============================================================
              // 1. FITUR: SMART GAS LEAK ALERT
              // ============================================================
              Card(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: bahayaGas
                            ? Colors.red.shade100
                            : Colors.green.shade100,
                        child: Icon(
                          bahayaGas
                              ? Icons.local_fire_department
                              : Icons.verified_user,
                          color: bahayaGas
                              ? Colors.red.shade800
                              : Colors.green.shade800,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '1. Smart Gas Leak Alert',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              bahayaGas
                                  ? 'BAHAYA: Kebocoran Gas Terdeteksi!'
                                  : 'Status Dapur Aman (Tidak Ada Kebocoran)',
                              style: TextStyle(
                                color: bahayaGas
                                    ? Colors.red.shade700
                                    : Colors.green.shade700,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              'Sensor MQ-2: $gasVal ppm • Push FCM Aktif',
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.black54),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // ============================================================
              // 2. FITUR: LOCK-DOOR AUTOMATIC (RTC DS1302 + IR MALAM + DEMO)
              // ============================================================
              Card(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '2. Lock-Door Automatic',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.teal.shade50,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.teal.shade200),
                            ),
                            child: Text(
                              'RTC: $jamRtc',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.teal.shade800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: pintuTerkunci
                              ? Colors.red.shade50
                              : Colors.blue.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: pintuTerkunci
                                ? Colors.red.shade300
                                : Colors.blue.shade300,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              pintuTerkunci ? Icons.lock : Icons.lock_open,
                              color: pintuTerkunci
                                  ? Colors.red.shade700
                                  : Colors.blue.shade700,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    pintuTerkunci
                                        ? 'PINTU TERKUNCI (Servo 90°)'
                                        : 'PINTU TERBUKA (Servo 0°)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: pintuTerkunci
                                          ? Colors.red.shade800
                                          : Colors.blue.shade800,
                                    ),
                                  ),
                                  Text(
                                    'Sensor IR Pintu: ${gerakIr ? "Objek Terdeteksi!" : "Aman / Kosong"}',
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.black54),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Kontrol Kunci Pintu dari HP',
                            style: TextStyle(fontSize: 14)),
                        subtitle: Text(
                          modeAutoKunci
                              ? 'Jadwal otomatis RTC aktif (22:00 - 05:00 WIB)'
                              : 'Mode manual dari HP sedang aktif',
                          style: const TextStyle(fontSize: 12),
                        ),
                        value: pintuTerkunci,
                        onChanged: (val) => _updateState({
                          'mode_auto_kunci': false,
                          'simulasi_jam_22': false,
                          'pintu_terkunci': val,
                        }),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: simulasiJam22
                                    ? Colors.deepOrange
                                    : const Color(0xFF1E3A8A),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => _updateState({
                                'mode_auto_kunci': true,
                                'simulasi_jam_22': !simulasiJam22,
                              }),
                              icon:
                                  const Icon(Icons.nightlight_round, size: 18),
                              label: Text(
                                simulasiJam22
                                    ? 'Stop Simulasi Malam'
                                    : 'Simulasi Jam 22:00 / Malam',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          ),
                          if (!modeAutoKunci) ...[
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => _updateState({
                                'mode_auto_kunci': true,
                                'simulasi_jam_22': false,
                              }),
                              child: const Text('Auto RTC'),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // ============================================================
              // MODE OTOMATIS SENSOR (JEMURAN & LAMPU)
              // ============================================================
              Card(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                elevation: 1,
                child: SwitchListTile(
                  title: const Text(
                    'Otomasi Sensor Jemuran & Lampu',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  subtitle: Text(
                    modeAuto
                        ? 'Aktif: Servo & Lampu dikendalikan sensor Hujan & LDR'
                        : 'Manual: Kamu dapat menggerakkan jemuran & lampu dari HP',
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: modeAuto,
                  onChanged: (val) => _updateState({'mode_auto': val}),
                ),
              ),

              const SizedBox(height: 12),

              // ============================================================
              // 3. FITUR: SMART CLOTHESLINE AUTOMATIC
              // ============================================================
              Card(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: hujan
                                ? Colors.indigo.shade100
                                : Colors.amber.shade100,
                            child: Icon(
                              hujan ? Icons.umbrella : Icons.wb_sunny,
                              color: hujan
                                  ? Colors.indigo.shade800
                                  : Colors.orange.shade800,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '3. Smart Clothesline Automatic',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15),
                                ),
                                Text(
                                  'Cuaca: ${hujan ? "Hujan Terdeteksi" : "Cerah"} • Posisi: ${servoAtapTutup ? "Jemuran Masuk (Aman)" : "Jemuran di Luar"}',
                                  style: const TextStyle(
                                      fontSize: 12.5, color: Colors.black87),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (!modeAuto) ...[
                        const Divider(height: 20),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Masukkan Jemuran (Manual)'),
                          value: servoAtapTutup,
                          onChanged: (val) =>
                              _updateState({'servo_atap_tutup': val}),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 12),

              // ============================================================
              // 4. FITUR: ON/OFF LIGHTS AUTOMATIC
              // ============================================================
              Card(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: relayLampuNyala
                                ? Colors.amber.shade200
                                : Colors.grey.shade200,
                            child: Icon(
                              relayLampuNyala
                                  ? Icons.lightbulb
                                  : Icons.lightbulb_outline,
                              color: relayLampuNyala
                                  ? Colors.amber.shade900
                                  : Colors.grey.shade700,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '4. On/Off Lights Automatic',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15),
                                ),
                                Text(
                                  'Cahaya: ${cahayaGelap ? "Gelap / Malam" : "Terang / Pagi"} • 5 LED: ${relayLampuNyala ? "MENYALA" : "MATI"}',
                                  style: const TextStyle(
                                      fontSize: 12.5, color: Colors.black87),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (!modeAuto) ...[
                        const Divider(height: 20),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Nyalakan 5 Lampu LED (Manual)'),
                          value: relayLampuNyala,
                          onChanged: (val) =>
                              _updateState({'relay_lampu_nyala': val}),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 18),

              // ============================================================
              // RIWAYAT PERINGATAN REAL-TIME (ALARM LOGS)
              // ============================================================
              const Text(
                'Riwayat Peringatan Keamanan',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 8),
              StreamBuilder<List>(
                stream: _logsStream,
                builder: (context, logSnap) {
                  if (!logSnap.hasData || logSnap.data!.isEmpty) {
                    return const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Belum ada riwayat peringatan bahaya.',
                          style: TextStyle(color: Colors.black54, fontSize: 13),
                        ),
                      ),
                    );
                  }

                  return Column(
                    children: logSnap.data!.map((log) {
                      final isGas = log['jenis_alarm'] == 'GAS_BOCOR';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: Icon(
                            isGas
                                ? Icons.local_fire_department
                                : Icons.sensors,
                            color: isGas ? Colors.red : Colors.deepOrange,
                          ),
                          title: Text(
                            log['judul'] ?? 'Peringatan Sistem',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          subtitle: Text(
                            '${log['pesan'] ?? ''}\nWaktu: ${_formatWaktu(log['created_at'])}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          isThreeLine: true,
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}