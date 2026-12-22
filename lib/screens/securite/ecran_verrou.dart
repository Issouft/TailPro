import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/utilisateur.dart';
import '../../providers.dart';
import '../../services/code_pin.dart';
import '../saisie_texte_dialog.dart';
import 'dialogues_pin.dart';

/// Écran du code PIN : on choisit son nom (s'il y a plusieurs comptes), puis
/// on tape son code sur un clavier à gros boutons.
class EcranVerrou extends ConsumerStatefulWidget {
  const EcranVerrou({super.key, required this.onOuvert, this.preselection});

  /// Appelé avec la personne dont le code est correct.
  final ValueChanged<Utilisateur> onOuvert;

  /// Compte choisi d'office (la dernière personne connectée).
  final int? preselection;

  @override
  ConsumerState<EcranVerrou> createState() => _EcranVerrouState();
}

class _EcranVerrouState extends ConsumerState<EcranVerrou> {
  /// Après ce nombre d'erreurs, attente de [_attente] avant chaque nouvel essai.
  static const _essaisLibres = 5;
  static const _attente = Duration(seconds: 30);

  late int? _choisi = widget.preselection;
  String _saisie = '';
  String? _erreur;
  int _echecs = 0;
  DateTime? _bloqueJusqua;
  Timer? _minuteur;
  bool _biometrieDisponible = false;
  bool _biometrieEnCours = false;
  bool _biometrieAutoTentee = false;

  @override
  void initState() {
    super.initState();
    _verifierBiometrie();
  }

  Future<void> _verifierBiometrie() async {
    final dispo = await ref.read(biometrieProvider).disponible();
    if (mounted && dispo) setState(() => _biometrieDisponible = true);
  }

  Future<void> _deverrouillerBiometrie(Utilisateur u) async {
    if (_biometrieEnCours || _secondesRestantes > 0) return;
    setState(() {
      _biometrieEnCours = true;
      _erreur = null;
    });
    final ok = await ref
        .read(biometrieProvider)
        .authentifier('Déverrouiller Tail Pro (${u.nom})');
    if (!mounted) return;
    setState(() => _biometrieEnCours = false);
    if (ok) {
      _echecs = 0;
      _saisie = '';
      widget.onOuvert(u);
    }
  }

  @override
  void dispose() {
    _minuteur?.cancel();
    super.dispose();
  }

  int get _secondesRestantes {
    final fin = _bloqueJusqua;
    if (fin == null) return 0;
    return max(0, fin.difference(DateTime.now()).inMilliseconds / 1000).ceil();
  }

  void _echec(String message) {
    _echecs++;
    _saisie = '';
    _erreur = message;
    if (_echecs >= _essaisLibres) {
      _bloqueJusqua = DateTime.now().add(_attente);
      _minuteur?.cancel();
      _minuteur = Timer.periodic(const Duration(seconds: 1), (t) {
        if (_secondesRestantes == 0) {
          t.cancel();
          _bloqueJusqua = null;
        }
        if (mounted) setState(() {});
      });
    }
  }

  void _touche(String chiffre, Utilisateur u) {
    if (_secondesRestantes > 0 || _saisie.length >= CodePin.longueurMax) return;
    setState(() {
      _saisie += chiffre;
      _erreur = null;
    });
  }

  void _effacer() {
    if (_saisie.isEmpty) return;
    setState(() => _saisie = _saisie.substring(0, _saisie.length - 1));
  }

  void _valider(Utilisateur u) {
    if (_secondesRestantes > 0 || _saisie.isEmpty) return;
    if (u.pinCorrect(_saisie)) {
      _echecs = 0;
      _saisie = '';
      widget.onOuvert(u);
    } else {
      setState(() => _echec('Code PIN incorrect'));
    }
  }

  Future<void> _oublie(Utilisateur u) async {
    if (!u.estAdmin || u.secours == null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Code PIN oublié'),
          content: Text(u.estAdmin
              ? 'Ce compte n\'a pas de code de secours. Un autre administrateur peut '
                  'vous donner un nouveau code PIN.'
              : 'Demandez à l\'administrateur de l\'atelier de vous donner un nouveau code PIN.'),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );
      return;
    }
    if (_secondesRestantes > 0) return;
    final code = await saisirTexte(
      context,
      titre: 'Code de secours',
      libelle: 'Code noté sur papier (ex. ABCD-EFGH)',
      boutonOk: 'Valider',
    );
    if (code == null || !mounted) return;
    if (!u.secoursCorrect(code)) {
      setState(() => _echec('Code de secours incorrect'));
      return;
    }
    final pin = await choisirPin(context, pour: 'Choisissez le nouveau code PIN de ${u.nom}.');
    if (pin == null || !mounted) return;
    final repo = ref.read(utilisateurRepositoryProvider);
    await repo.definirPin(u.id!, pin);
    // L'ancien code de secours a servi : on en donne un nouveau.
    final nouveau = await repo.nouveauSecours(u.id!);
    if (!mounted) return;
    await montrerCodeSecours(context, nouveau);
    ref.invalidate(utilisateursProvider);
    final liste = await ref.read(utilisateursProvider.future);
    final aJour = liste.where((x) => x.id == u.id).firstOrNull;
    if (aJour != null && mounted) widget.onOuvert(aJour);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final atelier = ref.watch(parametresProvider).value?.nomAtelier;
    final utilisateurs = ref.watch(utilisateursProvider);
    return PopScope(
      canPop: false, // le bouton retour ne fait pas passer le verrou
      child: Scaffold(
        body: SafeArea(
          child: utilisateurs.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Erreur : $e')),
            data: (liste) {
              final comptes = liste.where((u) => u.aUnPin).toList();
              if (comptes.isEmpty) return const Center(child: Text('Aucun compte avec un code PIN.'));
              final u = comptes.firstWhere((c) => c.id == _choisi, orElse: () => comptes.first);
              return _contenu(theme, atelier, comptes, u);
            },
          ),
        ),
      ),
    );
  }

  Widget _contenu(ThemeData theme, String? atelier, List<Utilisateur> comptes, Utilisateur u) {
    final attente = _secondesRestantes;
    final bioActive = ref.watch(parametresProvider).value?.biometrieActive ?? true;
    final bioAutorisee =
        _biometrieDisponible && bioActive && (comptes.length == 1 || u.estAdmin);
    if (bioAutorisee && !_biometrieAutoTentee && attente == 0) {
      _biometrieAutoTentee = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _deverrouillerBiometrie(u);
      });
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Icon(Icons.lock_outline, size: 40, color: theme.colorScheme.primary),
            const SizedBox(height: 8),
            Text(atelier ?? 'Tail Pro', style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (comptes.length > 1) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final c in comptes)
                    ChoiceChip(
                      avatar: Icon(c.estAdmin ? Icons.admin_panel_settings_outlined : Icons.person_outline),
                      label: Text(c.nom),
                      selected: c.id == u.id,
                      onSelected: (_) => setState(() {
                        _choisi = c.id;
                        _saisie = '';
                        _erreur = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            Text('Code PIN de ${u.nom}', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            _Points(nombre: _saisie.length),
            SizedBox(
              height: 40,
              child: Center(
                child: Text(
                  attente > 0 ? 'Trop d\'erreurs : réessayez dans $attente s' : (_erreur ?? ''),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            ),
            _Clavier(
              actif: attente == 0,
              onChiffre: (c) => _touche(c, u),
              onEffacer: _effacer,
              onValider: () => _valider(u),
            ),
            if (bioAutorisee) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: attente == 0 && !_biometrieEnCours
                    ? () => _deverrouillerBiometrie(u)
                    : null,
                icon: const Icon(Icons.fingerprint),
                label: const Text('Déverrouiller par empreinte'),
              ),
            ],
            const SizedBox(height: 8),
            TextButton(onPressed: () => _oublie(u), child: const Text('Code PIN oublié ?')),
          ],
        ),
      ),
    );
  }
}

/// Un rond par chiffre tapé (au moins quatre ronds affichés).
class _Points extends StatelessWidget {
  const _Points({required this.nombre});

  final int nombre;

  @override
  Widget build(BuildContext context) {
    final couleur = Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < max(CodePin.longueurMin, nombre); i++)
          Container(
            width: 16,
            height: 16,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < nombre ? couleur : null,
              border: Border.all(color: couleur, width: 2),
            ),
          ),
      ],
    );
  }
}

class _Clavier extends StatelessWidget {
  const _Clavier({
    required this.actif,
    required this.onChiffre,
    required this.onEffacer,
    required this.onValider,
  });

  final bool actif;
  final ValueChanged<String> onChiffre;
  final VoidCallback onEffacer;
  final VoidCallback onValider;

  @override
  Widget build(BuildContext context) {
    Widget ligne(List<Widget> touches) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: touches),
        );
    Widget chiffre(String c) => _Touche(onTap: actif ? () => onChiffre(c) : null, child: Text(c));
    return Column(
      children: [
        ligne([chiffre('1'), chiffre('2'), chiffre('3')]),
        ligne([chiffre('4'), chiffre('5'), chiffre('6')]),
        ligne([chiffre('7'), chiffre('8'), chiffre('9')]),
        ligne([
          _Touche(
            onTap: onEffacer,
            discret: true,
            semantique: 'Effacer',
            child: const Icon(Icons.backspace_outlined),
          ),
          chiffre('0'),
          _Touche(
            onTap: actif ? onValider : null,
            principal: true,
            semantique: 'Valider',
            child: const Icon(Icons.check),
          ),
        ]),
      ],
    );
  }
}

class _Touche extends StatelessWidget {
  const _Touche({
    required this.onTap,
    required this.child,
    this.discret = false,
    this.principal = false,
    this.semantique,
  });

  final VoidCallback? onTap;
  final Widget child;
  final bool discret;
  final bool principal;
  final String? semantique;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fond = principal
        ? scheme.primary
        : (discret ? Colors.transparent : scheme.surfaceContainerHighest);
    final texte = principal ? scheme.onPrimary : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Semantics(
        button: true,
        label: semantique,
        child: Material(
          color: fond,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 72,
              height: 72,
              child: Center(
                child: IconTheme(
                  data: IconThemeData(color: texte, size: 28),
                  child: DefaultTextStyle(
                    style: TextStyle(fontSize: 28, color: texte, fontWeight: FontWeight.w500),
                    child: child,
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
