import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

const String apiBase = 'https://mega-dados-baixador.onrender.com';

void main() => runApp(const MegaDadosApp());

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
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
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

  Future<void> _baixar() async {
    if (_linkAtual == null) return;
    final uri = Uri.parse('$apiBase/download').replace(
      queryParameters: {'url': _linkAtual!, 'q': _qualidade.toString()},
    );
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível iniciar o download.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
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
                    style:
                        TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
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
              'Cole o link do vídeo, escolha a qualidade e guarde-o no telemóvel.',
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
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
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
                              onPressed: _baixar,
                              icon: const Icon(Icons.download),
                              label: Text('Baixar vídeo (${_qualidade}p)'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'O download abre no navegador e pode demorar alguns segundos a começar.',
                            style: TextStyle(
                                color: Color(0xFF4A5B86), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 30),
            const Text(
              'Use apenas para vídeos que tem direito de guardar.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFFA9B6DC), fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
