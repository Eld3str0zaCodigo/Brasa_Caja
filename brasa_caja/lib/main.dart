import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'api.dart';
import 'form_feedback.dart';
import 'workspace.dart';

const ink = Color(0xff232820),
    cream = Color(0xfff8f6ef),
    ember = Color(0xffa43c1b);
void main() => runApp(const BrasaApp());

class BrasaApp extends StatelessWidget {
  const BrasaApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Brasa Caja',
    locale: const Locale('es', 'PE'),
    supportedLocales: const [Locale('es', 'PE')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: 'DM Sans',
      colorScheme: ColorScheme.fromSeed(
        seedColor: ember,
        primary: ember,
        surface: cream,
      ),
      scaffoldBackgroundColor: cream,
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        filled: true,
        fillColor: Colors.white,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 46),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    ),
    home: const Login(),
  );
}

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final feedback = FormFeedback();
  final api = Api(),
      user = TextEditingController(text: 'caja'),
      password = TextEditingController(),
      url = TextEditingController(text: Api.defaultUrl);
  bool busy = false, visible = false, configure = false;
  String area = 'caja', error = '';
  @override
  void dispose() {
    user.dispose();
    password.dispose();
    url.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (busy) return;
    if (!feedback.check(setState, {
      'Usuario': user.text.trim().isEmpty ? 'Ingresa tu usuario.' : null,
      'Contraseña': password.text.isEmpty ? 'Ingresa tu contraseña.' : null,
      'URL de la API':
          configure && url.text.trim().isEmpty
              ? 'Ingresa la dirección de la API.'
              : null,
    })) {
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      api.url = url.text.trim();
      final result = await api.call('login', {
        'user': user.text.trim(),
        'password': password.text,
      });
      api.token = result['token'];
      if (result['role'] != area) {
        await api.call('logout', {});
        api.token = '';
        throw Failure('Elige el área correspondiente a esta cuenta.');
      }
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder:
              (_) => Workspace(
                api: api,
                role: result['role'],
                name: result['name'],
              ),
        ),
      );
      api.token = '';
      password.clear();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hero = Container(
      height: 210,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: ink,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/clasica.jpg',
            fit: BoxFit.cover,
            alignment: const Alignment(0, .1),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xf01f251d), Color(0x091f251d)],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Icon(
                  Icons.local_fire_department_rounded,
                  color: Color(0xffffac71),
                  size: 38,
                ),
                Text(
                  'Brasa Caja',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 40,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -2,
                  ),
                ),
                Text(
                  'Caja, cocina e inventario',
                  style: TextStyle(color: Colors.white, fontSize: 17),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    hero,
                    const SizedBox(height: 24),
                    const Text(
                      'Iniciar sesión',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text('Elige tu área de trabajo'),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final e
                            in {
                              'caja': ('Caja', Icons.point_of_sale),
                              'cocina': ('Cocina', Icons.soup_kitchen_outlined),
                              'admin': (
                                'Administración',
                                Icons.storefront_outlined,
                              ),
                            }.entries)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                              ),
                              child: Material(
                                color: area == e.key ? ink : Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: const BorderSide(
                                    color: Color(0xffdcd9cf),
                                  ),
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap:
                                      busy
                                          ? null
                                          : () => setState(() {
                                            area = e.key;
                                            user.text = e.key;
                                            password.clear();
                                            error = '';
                                          }),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    child: Column(
                                      children: [
                                        Icon(
                                          e.value.$2,
                                          color:
                                              area == e.key
                                                  ? Colors.white
                                                  : ink,
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          e.value.$1,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                            color:
                                                area == e.key
                                                    ? Colors.white
                                                    : ink,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      key: feedback.anchor('Usuario'),
                      controller: user,
                      autofillHints: const [AutofillHints.username],
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        errorText: feedback.error('Usuario'),
                        labelText: 'Usuario',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: feedback.anchor('Contraseña'),
                      controller: password,
                      autofillHints: const [AutofillHints.password],
                      obscureText: !visible,
                      onSubmitted: (_) => login(),
                      decoration: InputDecoration(
                        errorText: feedback.error('Contraseña'),
                        labelText: 'Contraseña',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: 'Mostrar u ocultar contraseña',
                          onPressed: () => setState(() => visible = !visible),
                          icon: Icon(
                            visible ? Icons.visibility_off : Icons.visibility,
                          ),
                        ),
                      ),
                    ),
                    if (error.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          error,
                          style: const TextStyle(color: ember),
                        ),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: busy ? null : login,
                      child: Text(
                        busy
                            ? 'Ingresando…'
                            : 'Ingresar a ${area == 'admin' ? 'administración' : area}',
                      ),
                    ),
                    TextButton.icon(
                      onPressed:
                          busy
                              ? null
                              : () => setState(() => configure = !configure),
                      icon: const Icon(Icons.settings_ethernet, size: 18),
                      label: const Text('Conexión con el servidor'),
                    ),
                    if (configure)
                      TextField(
                        key: feedback.anchor('URL de la API'),
                        controller: url,
                        keyboardType: TextInputType.url,
                        decoration: InputDecoration(
                          errorText: feedback.error('URL de la API'),
                          labelText: 'URL de la API',
                          hintText: 'http://servidor/brasa_api/index.php',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
