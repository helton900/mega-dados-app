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
