import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import 'online_action.dart';

enum _Mode { signIn, signUp, reset }

/// Sign in, create account and recover password, in one form.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> with OnlineAction {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  _Mode _mode = _Mode.signIn;
  bool _showPassword = false;
  bool _resetSent = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _go(_Mode mode) => setState(() {
    _mode = mode;
    failure = null;
    _resetSent = false;
  });

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final session = ref.read(sessionRepositoryProvider);
    final email = _email.text.trim();
    final ok = await run(
      () => switch (_mode) {
        _Mode.signIn => session.signIn(email, _password.text),
        _Mode.signUp => session.signUp(
          _name.text.trim(),
          email,
          _password.text,
        ),
        _Mode.reset => session.resetPassword(email),
      },
    );
    if (!ok || !mounted) return;
    if (_mode == _Mode.reset) {
      setState(() => _resetSent = true);
    } else {
      TextInput.finishAutofillContext(); // Offers to save the password.
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (title, button) = switch (_mode) {
      _Mode.signIn => ('Entrar', 'Entrar'),
      _Mode.signUp => ('Criar conta', 'Criar conta'),
      _Mode.reset => ('Recuperar senha', 'Enviar e-mail'),
    };
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Vamos às Compras', style: text.displaySmall),
                      const SizedBox(height: 4),
                      Text(
                        'A despensa e a lista da casa, iguais em todos os '
                        'celulares.',
                        style: text.bodyLarge,
                      ),
                      const SizedBox(height: 32),
                      Text(title, style: text.titleLarge),
                      const SizedBox(height: 16),
                      if (_mode == _Mode.signUp) ...[
                        TextFormField(
                          key: const Key('auth-name'),
                          controller: _name,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.givenName],
                          decoration: const InputDecoration(
                            labelText: 'Como quer ser chamado(a)?',
                          ),
                          validator: (v) =>
                              v!.trim().isEmpty ? 'Escreva seu nome' : null,
                        ),
                        const SizedBox(height: 16),
                      ],
                      TextFormField(
                        key: const Key('auth-email'),
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        textInputAction: _mode == _Mode.reset
                            ? TextInputAction.done
                            : TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(labelText: 'E-mail'),
                        validator: (v) =>
                            RegExp(r'^\S+@\S+\.\S+$').hasMatch(v!.trim())
                            ? null
                            : 'Confira o e-mail',
                        onFieldSubmitted: _mode == _Mode.reset
                            ? (_) => _submit()
                            : null,
                      ),
                      if (_mode != _Mode.reset) ...[
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const Key('auth-password'),
                          controller: _password,
                          obscureText: !_showPassword,
                          textInputAction: TextInputAction.done,
                          autofillHints: [
                            _mode == _Mode.signUp
                                ? AutofillHints.newPassword
                                : AutofillHints.password,
                          ],
                          decoration: InputDecoration(
                            labelText: 'Senha',
                            suffixIcon: IconButton(
                              tooltip: _showPassword
                                  ? 'Esconder senha'
                                  : 'Mostrar senha',
                              icon: Icon(
                                _showPassword
                                    ? Icons.visibility_off_rounded
                                    : Icons.visibility_rounded,
                              ),
                              onPressed: () => setState(
                                () => _showPassword = !_showPassword,
                              ),
                            ),
                          ),
                          validator: (v) => v!.isEmpty
                              ? 'Escreva a senha'
                              : _mode == _Mode.signUp && v.length < 6
                              ? 'Use pelo menos 6 caracteres'
                              : null,
                          onFieldSubmitted: (_) => _submit(),
                        ),
                      ],
                      const SizedBox(height: 16),
                      failureText(context),
                      if (_resetSent)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            'Se houver uma conta com esse e-mail, o link para '
                            'criar outra senha chega em instantes. Olhe também '
                            'o spam.',
                            style: text.bodyMedium,
                          ),
                        ),
                      const SizedBox(height: 16),
                      BusyButton(
                        key: const Key('auth-submit'),
                        busy: busy,
                        label: button,
                        onPressed: _submit,
                      ),
                      const SizedBox(height: 8),
                      if (_mode == _Mode.signIn) ...[
                        TextButton(
                          onPressed: () => _go(_Mode.signUp),
                          child: const Text('Criar conta'),
                        ),
                        TextButton(
                          onPressed: () => _go(_Mode.reset),
                          child: const Text('Esqueci a senha'),
                        ),
                      ] else
                        TextButton(
                          onPressed: () => _go(_Mode.signIn),
                          child: const Text('Já tenho conta'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
