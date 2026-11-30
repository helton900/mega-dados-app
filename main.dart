import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

const String apiBase = 'https://mega-dados-baixador.onrender.com';
const String whatsappLink =
    'https://wa.me/258841960180?text=Ol%C3%A1%2C%20preciso%20de%20ajuda%20com%20o%20Mega%20Dados';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Notificacoes.iniciar();
  Gestor.i.carregar();
  runApp(const MegaDadosApp());
}

// ---------------------------------------------------------------
// Notificações
// ---------------------------------------------------------------
class Notificacoes {
  static final FlutterLocalNotificationsPlugin _n =
      FlutterLocalNotificationsPlugin();

  static Future<void> iniciar() async {
    try {
      await _n.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ));
      await _n
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }

  static void mostrar(int id, String titulo, String corpo,
      {int? pct, bool fim = false}) {
    try {
      final d = AndroidNotificationDetails(
        'downloads',
        'Downloads',
        channelDescription: 'Progresso dos downloads',
        importance: Importance.low,
        priority: Priority.low,
        onlyAlertOnce: true,
        ongoing: !fim,
        showProgress: !fim,
        indeterminate: !fim && pct == null,
        maxProgress: 100,
        progress: pct ?? 0,
      );
      _n.show(id, titulo, corpo, NotificationDetails(android: d));
    } catch (_) {}
  }
}

// ---------------------------------------------------------------
// Gestor de downloads
// ---------------------------------------------------------------
int _contadorId = 100;

class DownloadTask {
  final String titulo;
  final int qualidade;
  final bool audio;
  final int id = _contadorId++;
  String estado = 'preparando'; // preparando, baixando, guardando, erro
  double? progresso;
  String? erro;
  int ultimoPct = -1;
  DownloadTask(this.titulo, this.qualidade, this.audio);
}

class Gestor extends ChangeNotifier {
  static final Gestor i = Gestor._();
  Gestor._();

  final List<DownloadTask> ativos = [];
  List<File> ficheiros = [];

  Future<Directory> pasta() async {
    final base = await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/MEGADADOS');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<void> carregar() async {
    try {
      final d = await pasta();
      final lista = d.listSync().whereType<File>().where((f) {
        final p = f.path.toLowerCase();
        return p.endsWith('.mp4') || p.endsWith('.mp3');
      }).toList();
      lista.sort(
          (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      ficheiros = lista;
    } catch (_) {}
    notifyListeners();
  }

  Future<void> iniciar(String link, String titulo, int q, bool audio) async {
    final tarefa = DownloadTask(titulo, q, audio);
    ativos.insert(0, tarefa);
    notifyListeners();
    Notificacoes.mostrar(tarefa.id, 'Mega Dados', 'A preparar: $titulo');

    String? caminho;
    try {
      final d = await pasta();
      var nome = titulo.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
      if (nome.length > 40) nome = nome.substring(0, 40);
      if (nome.isEmpty) nome = 'video';
      final ext = audio ? 'mp3' : 'mp4';
      final sufixo = audio ? 'audio' : '${q}p';
      caminho =
          '${d.path}/${nome}_${sufixo}_${DateTime.now().millisecondsSinceEpoch}.$ext';

      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(minutes: 3),
        receiveTimeout: const Duration(minutes: 10),
      ));

      await dio.download(
        '$apiBase/download',
        caminho,
        queryParameters: {
          'url': link,
          'q': q,
          'formato': audio ? 'mp3' : 'mp4',
        },
        onReceiveProgress: (recebido, total) {
          tarefa.estado = 'baixando';
          tarefa.progresso = total > 0 ? recebido / total : null;
          final pct = total > 0 ? (recebido * 100 ~/ total) : -1;
          if (pct != tarefa.ultimoPct) {
            tarefa.ultimoPct = pct;
            Notificacoes.mostrar(tarefa.id, 'A baixar', titulo,
                pct: pct >= 0 ? pct : null);
          }
          notifyListeners();
        },
      );

      tarefa.estado = 'guardando';
      tarefa.progresso = null;
      notifyListeners();

      if (!audio) {
        try {
          if (!await Gal.hasAccess(toAlbum: true)) {
            await Gal.requestAccess(toAlbum: true);
          }
          await Gal.putVideo(caminho, album: 'MEGADADOS');
        } catch (_) {}
      }

      ativos.remove(tarefa);
      Notificacoes.mostrar(tarefa.id, 'Download concluído', titulo, fim: true);
      await carregar();
    } catch (e) {
      tarefa.estado = 'erro';
      tarefa.erro = 'Não foi possível baixar. Tente novamente.';
      Notificacoes.mostrar(tarefa.id, 'Falha no download', titulo, fim: true);
      if (caminho != null) {
        try {
          final f = File(caminho);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      notifyListeners();
    }
  }

  Future<void> apagar(File f) async {
    try {
      await f.delete();
    } catch (_) {}
    await carregar();
  }

  void removerTarefa(DownloadTask t) {
    ativos.remove(t);
    notifyListeners();
  }
}

// ---------------------------------------------------------------
// App
// ---------------------------------------------------------------
class MegaDadosApp extends StatelessWidget {
  const MegaDadosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mega Dados',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0A0F24),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3D7BFF),
          brightness: Brightness.dark,
        ),
      ),
      home: const Principal(),
    );
  }
}

class Principal extends StatefulWidget {
  const Principal({super.key});

  @override
  State<Principal> createState() => _PrincipalState();
}

class _PrincipalState extends State<Principal> {
  int _aba = 0;
  final GlobalKey<HomePageState> _homeKey = GlobalKey<HomePageState>();
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    // Link recebido quando o app estava fechado
    ReceiveSharingIntent.instance.getInitialMedia().then((lista) {
      _tratar(lista);
      ReceiveSharingIntent.instance.reset();
    });
    // Link recebido com o app aberto
    _sub = ReceiveSharingIntent.instance.getMediaStream().listen(_tratar);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _tratar(List<SharedMediaFile> lista) {
    for (final f in lista) {
      final m = RegExp(r'https?://\S+').firstMatch(f.path);
      if (m != null) {
        final link = m.group(0)!;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() => _aba = 0);
          _homeKey.currentState?.receberLink(link);
        });
        break;
      }
    }
  }

  void _mudar(int i) {
    setState(() => _aba = i);
    if (i == 1) Gestor.i.carregar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _aba,
        children: [
          HomePage(key: _homeKey, aoIniciar: () => _mudar(1)),
          const BaixadosPage(),
        ],
      ),
      bottomNavigationBar: AnimatedBuilder(
        animation: Gestor.i,
        builder: (context, _) {
          final n = Gestor.i.ativos.where((t) => t.estado != 'erro').length;
          return NavigationBar(
            selectedIndex: _aba,
            onDestinationSelected: _mudar,
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.download_outlined),
                selectedIcon: Icon(Icons.download),
                label: 'Baixar',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: n > 0,
                  label: Text('$n'),
                  child: const Icon(Icons.video_library_outlined),
                ),
                selectedIcon: const Icon(Icons.video_library),
                label: 'Baixados',
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------
// Separador "Baixar"
// ---------------------------------------------------------------
class HomePage extends StatefulWidget {
  final VoidCallback aoIniciar;
  const HomePage({super.key, required this.aoIniciar});

  @override
  State<HomePage> createState() => HomePageState();
}

class HomePageState extends State<HomePage> {
  final TextEditingController _controller = TextEditingController();
  int _qualidade = 720;
  bool _carregando = false;
  String _mensagemCarregando = 'A procurar o vídeo…';
  String? _erro;

  String? _titulo;
  String? _capa;
  String? _linkAtual;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void receberLink(String link) {
    setState(() => _controller.text = link);
    _buscar();
  }

  Future<void> _colar() async {
    final dados = await Clipboard.getData(Clipboard.kTextPlain);
    final texto = dados?.text?.trim();
    if (texto != null && texto.isNotEmpty) {
      setState(() => _controller.text = texto);
    }
  }

  Future<void> _buscar() async {
    final link = _controller.text.trim();
    if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(link)) {
      setState(() {
        _erro = 'Cole um link válido, começando por http:// ou https://';
        _titulo = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _carregando = true;
      _mensagemCarregando = 'A procurar o vídeo…';
      _erro = null;
      _titulo = null;
      _capa = null;
      _linkAtual = null;
    });

    final aviso = Timer(const Duration(seconds: 6), () {
      if (mounted && _carregando) {
        setState(() => _mensagemCarregando =
            'O servidor está a acordar. Pode demorar até 1 minuto, aguarde…');
      }
    });

    try {
      final uri = Uri.parse('$apiBase/baixar').replace(
        queryParameters: {'url': link},
      );
      final resposta = await http.get(uri).timeout(const Duration(seconds: 90));
      Map<String, dynamic>? dados;
      try {
        dados = jsonDecode(utf8.decode(resposta.bodyBytes))
            as Map<String, dynamic>;
      } catch (_) {}

      if (resposta.statusCode != 200 ||
          dados == null ||
          dados['link_video'] == null) {
        setState(() => _erro =
            'Não foi possível baixar este vídeo. Confirme se o link está correto e se o vídeo é público.');
      } else {
        setState(() {
          _titulo = (dados!['titulo'] ?? 'Vídeo encontrado').toString();
          _capa = dados['capa']?.toString();
          _linkAtual = link;
        });
      }
    } on TimeoutException {
      setState(() => _erro = 'O servidor demorou demasiado. Tente novamente.');
    } catch (_) {
      setState(() => _erro =
          'Não foi possível ligar ao servidor. Verifique a internet e tente novamente.');
    } finally {
      aviso.cancel();
      if (mounted) setState(() => _carregando = false);
    }
  }

  void _baixar(bool audio) {
    if (_linkAtual == null || _titulo == null) return;
    Gestor.i.iniciar(_linkAtual!, _titulo!, _qualidade, audio);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Download iniciado. Veja em Baixados.')),
    );
    widget.aoIniciar();
  }

  Future<void> _contacto() async {
    final ok = await launchUrl(Uri.parse(whatsappLink),
        mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível abrir o WhatsApp.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF3D7BFF), Color(0xFF8A5CFF)],
                  ),
                ),
                child: const Text('M',
                    style:
                        TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              ),
              const SizedBox(width: 12),
              const Text('Mega ',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              const Text('Dados',
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF5E92FF))),
            ],
          ),
          const SizedBox(height: 28),
          const Text(
            'Baixe vídeos das redes sociais, grátis.',
            style: TextStyle(
                fontSize: 28, fontWeight: FontWeight.w800, height: 1.15),
          ),
          const SizedBox(height: 10),
          const Text(
            'Cole o link ou use Partilhar → Mega Dados no TikTok e Instagram.',
            style: TextStyle(color: Color(0xFFA9B6DC), fontSize: 15),
          ),
          const SizedBox(height: 22),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              hintText: 'Cole aqui o link do vídeo',
              filled: true,
              fillColor: const Color(0xFF141D4A),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFF2A3573)),
              ),
              suffixIcon: IconButton(
                tooltip: 'Colar',
                icon: const Icon(Icons.content_paste),
                onPressed: _colar,
              ),
            ),
            onSubmitted: (_) => _buscar(),
          ),
          const SizedBox(height: 14),
          const Text('Qualidade do vídeo',
              style: TextStyle(color: Color(0xFFA9B6DC), fontSize: 13)),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 480, label: Text('480p\nPoupa dados')),
                ButtonSegment(value: 720, label: Text('720p\nRecomendado')),
                ButtonSegment(value: 1080, label: Text('1080p\nMáxima')),
              ],
              selected: {_qualidade},
              onSelectionChanged: (s) => setState(() => _qualidade = s.first),
              style: const ButtonStyle(
                textStyle: WidgetStatePropertyAll(
                    TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            ),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 52,
            child: FilledButton(
              onPressed: _carregando ? null : _buscar,
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('Baixar',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 18),
          if (_carregando)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 3)),
                  const SizedBox(width: 14),
                  Flexible(
                    child: Text(_mensagemCarregando,
                        style: const TextStyle(color: Color(0xFFA9B6DC))),
                  ),
                ],
              ),
            ),
          if (_erro != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF3A1020),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF7A3045)),
              ),
              child: Text(_erro!,
                  style: const TextStyle(color: Color(0xFFFFB4C2))),
            ),
          if (_titulo != null)
            Card(
              clipBehavior: Clip.antiAlias,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_capa != null)
                    Image.network(
                      _capa!,
                      height: 220,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('✔ VÍDEO ENCONTRADO',
                            style: TextStyle(
                                color: Color(0xFF0F8A5F),
                                fontSize: 12,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        Text(_titulo!,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Color(0xFF0A1330),
                                fontSize: 16,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: FilledButton.icon(
                            onPressed: () => _baixar(false),
                            icon: const Icon(Icons.download),
                            label: Text('Baixar vídeo (${_qualidade}p)'),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          height: 46,
                          child: OutlinedButton.icon(
                            onPressed: () => _baixar(true),
                            icon: const Icon(Icons.music_note),
                            label: const Text('Só áudio (MP3)'),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'O vídeo fica na pasta MEGADADOS e aparece em Baixados.',
                          style: TextStyle(
                              color: Color(0xFF4A5B86), fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: _contacto,
            icon: const Icon(Icons.chat),
            label: const Text('Falar com o suporte (WhatsApp)'),
          ),
          const SizedBox(height: 18),
          const Text(
            'Use apenas para vídeos que tem direito de guardar.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFFA9B6DC), fontSize: 12),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------
// Separador "Baixados"
// ---------------------------------------------------------------
class BaixadosPage extends StatelessWidget {
  const BaixadosPage({super.key});

  String _tamanho(int b) {
    if (b >= 1048576) return '${(b / 1048576).toStringAsFixed(1)} MB';
    return '${(b / 1024).toStringAsFixed(0)} KB';
  }

  String _nomeBonito(File f) {
    var n = f.uri.pathSegments.last;
    n = n.replaceAll(RegExp(r'\.(mp4|mp3)$', caseSensitive: false), '');
    n = n.replaceAll(RegExp(r'_\d{10,}$'), '');
    return n.replaceAll('_', ' ');
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: AnimatedBuilder(
        animation: Gestor.i,
        builder: (context, _) {
          final g = Gestor.i;
          final vazio = g.ativos.isEmpty && g.ficheiros.isEmpty;

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const SizedBox(height: 8),
              const Text('Baixados',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text('Pasta: MEGADADOS',
                  style: TextStyle(color: Color(0xFFA9B6DC), fontSize: 13)),
              const SizedBox(height: 18),
              if (vazio)
                const Padding(
                  padding: EdgeInsets.only(top: 60),
                  child: Column(
                    children: [
                      Icon(Icons.video_library_outlined,
                          size: 56, color: Color(0xFF5E92FF)),
                      SizedBox(height: 12),
                      Text('Ainda não baixou nenhum vídeo.',
                          style: TextStyle(color: Color(0xFFA9B6DC))),
                    ],
                  ),
                ),
              for (final t in g.ativos) _cartaoAtivo(t, g),
              for (final f in g.ficheiros) _cartaoFicheiro(context, f, g),
            ],
          );
        },
      ),
    );
  }

  Widget _cartaoAtivo(DownloadTask t, Gestor g) {
    final erro = t.estado == 'erro';
    String texto;
    switch (t.estado) {
      case 'preparando':
        texto = 'A preparar no servidor… (pode demorar)';
        break;
      case 'baixando':
        texto = t.progresso != null
            ? 'A baixar… ${(t.progresso! * 100).toStringAsFixed(0)}%'
            : 'A baixar…';
        break;
      case 'guardando':
        texto = 'A guardar…';
        break;
      default:
        texto = t.erro ?? 'Erro';
    }

    return Card(
      color: erro ? const Color(0xFF3A1020) : const Color(0xFF141D4A),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                      '${t.titulo} (${t.audio ? 'MP3' : '${t.qualidade}p'})',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                if (erro)
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => g.removerTarefa(t),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(texto,
                style: TextStyle(
                    color: erro
                        ? const Color(0xFFFFB4C2)
                        : const Color(0xFFA9B6DC),
                    fontSize: 13)),
            if (!erro) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: t.estado == 'baixando' ? t.progresso : null,
                minHeight: 6,
                borderRadius: BorderRadius.circular(6),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cartaoFicheiro(BuildContext context, File f, Gestor g) {
    int tam = 0;
    try {
      tam = f.lengthSync();
    } catch (_) {}
    final mp3 = f.path.toLowerCase().endsWith('.mp3');
    return Card(
      color: const Color(0xFF141D4A),
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(mp3 ? Icons.music_note : Icons.play_circle_fill,
            size: 38, color: const Color(0xFF5E92FF)),
        title: Text(_nomeBonito(f),
            maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text('${mp3 ? 'Áudio' : 'Vídeo'} · ${_tamanho(tam)}'),
        onTap: () => OpenFilex.open(f.path),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Partilhar',
              icon: const Icon(Icons.share),
              onPressed: () =>
                  Share.shareXFiles([XFile(f.path)], text: 'Mega Dados'),
            ),
            IconButton(
              tooltip: 'Apagar',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Apagar?'),
                    content: const Text(
                        'Apaga a cópia guardada no app. A cópia na galeria não é apagada.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('Cancelar')),
                      TextButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('Apagar')),
                    ],
                  ),
                );
                if (ok == true) g.apagar(f);
              },
            ),
          ],
        ),
      ),
    );
  }
}
