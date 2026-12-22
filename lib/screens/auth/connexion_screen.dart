import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/icons/app_icons.dart';
import '../../providers.dart';
import '../../services/auth_service.dart';

/// Écran de connexion et d'inscription (Email / Mot de passe ou Google).
class ConnexionScreen extends ConsumerStatefulWidget {
  const ConnexionScreen({super.key});

  @override
  ConsumerState<ConnexionScreen> createState() => _ConnexionScreenState();
}

class _ConnexionScreenState extends ConsumerState<ConnexionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nom = TextEditingController();
  final _email = TextEditingController();
  final _motDePasse = TextEditingController();

  bool _modeInscription = false;
  bool _masquerMotDePasse = true;
  bool _enCours = false;
  String? _erreur;

  @override
  void dispose() {
    _nom.dispose();
    _email.dispose();
    _motDePasse.dispose();
    super.dispose();
  }

  Future<void> _restaurerAtelierSiExistant(CompteCloud compte) async {
    try {
      final atelierService = ref.read(atelierServiceProvider);
      final atelierId = await atelierService
          .atelierDeUtilisateur(compte.uid)
          .timeout(const Duration(seconds: 5));
      if (atelierId == null || atelierId.isEmpty) return;
      final membre = await atelierService
          .ecouterMonMembre(atelierId: atelierId, userUid: compte.uid)
          .first
          .timeout(const Duration(seconds: 5));
      if (membre == null || !membre.actif) return;
      final atelier = await atelierService
          .lireAtelier(atelierId)
          .timeout(const Duration(seconds: 5));
      await ref.read(etatSynchroRepositoryProvider).enregistrerMembre(
            membre,
            atelierNom: atelier?.nom ?? '',
          );
      if (atelier != null && atelier.nom.isNotEmpty) {
        final paramsRepo = ref.read(parametresRepositoryProvider);
        final params = await paramsRepo.lire();
        await paramsRepo.enregistrer(params.copyWith(nomAtelier: atelier.nom));
      }
      await ref
          .read(syncControllerProvider.notifier)
          .synchroniser()
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      // Hors-ligne ou atelier introuvable : l'utilisateur pourra configurer son atelier ensuite.
    }
  }

  Future<void> _soumettre() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _enCours = true;
      _erreur = null;
    });
    final auth = ref.read(authServiceProvider);
    try {
      if (_modeInscription) {
        await auth.inscrireEmail(
          nom: _nom.text.trim(),
          email: _email.text.trim(),
          motDePasse: _motDePasse.text,
        );
      } else {
        final compte = await auth.connecterEmail(
          email: _email.text.trim(),
          motDePasse: _motDePasse.text,
        );
        await _restaurerAtelierSiExistant(compte);
      }
      ref.invalidate(etatSynchroLocalProvider);
      ref.invalidate(parametresProvider);
    } on AuthException catch (e) {
      if (mounted) setState(() => _erreur = e.message);
    } catch (e) {
      if (mounted) setState(() => _erreur = 'Connexion impossible : $e');
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  Future<void> _connecterGoogle() async {
    setState(() {
      _enCours = true;
      _erreur = null;
    });
    try {
      final compte = await ref.read(authServiceProvider).connecterGoogle();
      await _restaurerAtelierSiExistant(compte);
      ref.invalidate(etatSynchroLocalProvider);
      ref.invalidate(parametresProvider);
    } on AuthException catch (e) {
      if (mounted) setState(() => _erreur = e.message);
    } catch (e) {
      if (mounted) setState(() => _erreur = 'Connexion Google impossible : $e');
    } finally {
      if (mounted) setState(() => _enCours = false);
    }
  }

  Future<void> _motDePasseOublie() async {
    final saisie = TextEditingController(text: _email.text.trim());
    final email = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mot de passe oublié'),
        content: TextField(
          controller: saisie,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Adresse email',
            hintText: 'nom@exemple.com',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, saisie.text.trim()),
            child: const Text('Envoyer'),
          ),
        ],
      ),
    );
    saisie.dispose();
    if (email == null || email.isEmpty || !mounted) return;
    try {
      await ref.read(authServiceProvider).reinitialiserMotDePasse(email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Un lien de réinitialisation a été envoyé à $email.')),
        );
      }
    } on AuthException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Icon(AppIcons.store, size: 48, color: scheme.primary),
                        const SizedBox(height: 12),
                        Text(
                          'Tail Pro',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _modeInscription
                              ? 'Créez votre compte pour gérer ou rejoindre un atelier.'
                              : 'Connectez-vous pour accéder à votre atelier.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(value: false, label: Text('Connexion')),
                            ButtonSegment(value: true, label: Text('Créer un compte')),
                          ],
                          selected: {_modeInscription},
                          onSelectionChanged: _enCours
                              ? null
                              : (s) => setState(() {
                                    _modeInscription = s.first;
                                    _erreur = null;
                                  }),
                        ),
                        const SizedBox(height: 16),
                        if (_modeInscription) ...[
                          TextFormField(
                            controller: _nom,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Nom complet',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                            validator: (v) => (v == null || v.trim().length < 2)
                                ? 'Entrez votre nom (2 caractères minimum)'
                                : null,
                          ),
                          const SizedBox(height: 12),
                        ],
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          decoration: const InputDecoration(
                            labelText: 'Adresse email',
                            prefixIcon: Icon(Icons.email_outlined),
                          ),
                          validator: (v) {
                            final t = v?.trim() ?? '';
                            if (t.isEmpty || !t.contains('@') || !t.contains('.')) {
                              return 'Adresse email invalide';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _motDePasse,
                          obscureText: _masquerMotDePasse,
                          autofillHints: _modeInscription
                              ? const [AutofillHints.newPassword]
                              : const [AutofillHints.password],
                          decoration: InputDecoration(
                            labelText: 'Mot de passe',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip: _masquerMotDePasse ? 'Afficher' : 'Masquer',
                              icon: Icon(
                                _masquerMotDePasse
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: () =>
                                  setState(() => _masquerMotDePasse = !_masquerMotDePasse),
                            ),
                          ),
                          validator: (v) => (v == null || v.length < 6)
                              ? '6 caractères minimum'
                              : null,
                        ),
                        if (!_modeInscription)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _enCours ? null : _motDePasseOublie,
                              child: const Text('Mot de passe oublié ?'),
                            ),
                          )
                        else
                          const SizedBox(height: 12),
                        if (_erreur != null) ...[
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: scheme.errorContainer,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              _erreur!,
                              style: TextStyle(color: scheme.onErrorContainer),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        FilledButton(
                          onPressed: _enCours ? null : _soumettre,
                          child: _enCours
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Text(_modeInscription ? 'Créer mon compte' : 'Se connecter'),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Expanded(child: Divider()),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Text(
                                'ou',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const Expanded(child: Divider()),
                          ],
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _enCours ? null : _connecterGoogle,
                          icon: const Icon(Icons.account_circle_outlined),
                          label: const Text('Continuer avec Google'),
                        ),
                      ],
                    ),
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
