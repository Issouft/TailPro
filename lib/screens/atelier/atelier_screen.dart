import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../providers.dart';
import '../../services/atelier_en_ligne.dart';

/// Membres de l'atelier (clé : atelierId).
final membresAtelierProvider = FutureProvider.autoDispose.family<List<MembreAtelier>, String>(
  (ref, id) => ref.watch(serviceAtelierProvider).membres(id),
);

/// Codes d'invitation pas encore utilisés (clé : atelierId).
final invitationsAtelierProvider =
    FutureProvider.autoDispose.family<List<InvitationAtelier>, String>(
  (ref, id) => ref.watch(serviceAtelierProvider).invitations(id),
);

/// Paramètres › Atelier en ligne : relier plusieurs téléphones au même atelier.
class AtelierScreen extends ConsumerWidget {
  const AtelierScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(serviceAtelierProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Atelier en ligne')),
      body: !service.disponible
          ? const _Message(
              icone: Icons.cloud_off,
              texte: 'Le service en ligne n\'a pas pu démarrer sur ce téléphone. '
                  'L\'appli marche normalement, mais seulement sur ce téléphone.',
            )
          : ref.watch(atelierProvider).when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => _Message(
                  icone: Icons.wifi_off,
                  texte: '$e',
                  bouton: 'Réessayer',
                  onBouton: () => ref.invalidate(atelierProvider),
                ),
                data: (etat) => etat == null
                    ? const _SansAtelier()
                    : etat.estAdmin
                        ? _VuePatron(etat)
                        : _VueEmploye(etat),
              ),
    );
  }
}

// ---------------------------------------------------------------- Aide commune

void _snack(BuildContext context, String texte) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texte)));

/// Fait [action] en montrant une attente ; les erreurs s'affichent en bas de l'écran.
/// Rend null en cas d'erreur.
Future<T?> _avecAttente<T>(BuildContext context, Future<T> Function() action) async {
  final navigateur = Navigator.of(context, rootNavigator: true);
  final messager = ScaffoldMessenger.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: Center(child: CircularProgressIndicator()),
    ),
  );
  try {
    return await action();
  } on ErreurAtelier catch (e) {
    messager.showSnackBar(SnackBar(content: Text(e.message)));
    return null;
  } finally {
    navigateur.pop();
  }
}

Future<bool> _confirmer(BuildContext context, String titre, String texte, String bouton) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titre),
        content: Text(texte),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(bouton)),
        ],
      ),
    ) ==
    true;

class _Message extends StatelessWidget {
  const _Message({required this.icone, required this.texte, this.bouton, this.onBouton});

  final IconData icone;
  final String texte;
  final String? bouton;
  final VoidCallback? onBouton;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icone, size: 48),
              const SizedBox(height: 16),
              Text(texte, textAlign: TextAlign.center),
              if (bouton != null) ...[
                const SizedBox(height: 16),
                FilledButton(onPressed: onBouton, child: Text(bouton!)),
              ],
            ],
          ),
        ),
      );
}

Widget _titre(BuildContext context, String t) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Text(t, style: Theme.of(context).textTheme.titleMedium),
    );

// ---------------------------------------------------------------- Pas encore d'atelier

class _SansAtelier extends StatelessWidget {
  const _SansAtelier();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void ouvrir(Widget ecran) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => ecran));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Reliez les téléphones de l\'atelier pour travailler à plusieurs. '
          'Ce téléphone n\'est relié à aucun atelier pour l\'instant.',
          style: theme.textTheme.bodyLarge,
        ),
        _titre(context, 'Vous êtes le patron'),
        FilledButton.icon(
          onPressed: () => ouvrir(const CompteAtelierScreen(creation: true)),
          icon: const Icon(Icons.add_business_outlined),
          label: const Text('Créer l\'atelier en ligne'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => ouvrir(const CompteAtelierScreen(creation: false)),
          icon: const Icon(Icons.login),
          label: const Text('J\'ai déjà un atelier : me connecter'),
        ),
        const SizedBox(height: 4),
        Text(
          'Avec votre e-mail et un mot de passe : vous retrouverez l\'atelier '
          'si vous changez de téléphone.',
          style: theme.textTheme.bodySmall,
        ),
        _titre(context, 'Vous êtes employé'),
        OutlinedButton.icon(
          onPressed: () => ouvrir(const RejoindreAtelierScreen()),
          icon: const Icon(Icons.group_add_outlined),
          label: const Text('Rejoindre avec un code'),
        ),
        const SizedBox(height: 4),
        Text(
          'Le patron vous donne un code à 6 caractères. Pas besoin d\'e-mail.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Patron

class _VuePatron extends ConsumerWidget {
  const _VuePatron(this.etat);

  final EtatAtelier etat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final membres = ref.watch(membresAtelierProvider(etat.atelierId));
    final invitations = ref.watch(invitationsAtelierProvider(etat.atelierId));
    final maintenant = DateTime.now();

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(membresAtelierProvider(etat.atelierId));
        ref.invalidate(invitationsAtelierProvider(etat.atelierId));
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: theme.colorScheme.primaryContainer,
            child: ListTile(
              leading: const Icon(Icons.cloud_done_outlined, size: 32),
              title: Text(etat.nomAtelier),
              subtitle: Text('Connecté comme patron\n${etat.email ?? ''}'),
              isThreeLine: true,
            ),
          ),
          _titre(context, 'Téléphones reliés'),
          membres.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('$e'),
            data: (liste) => Card(
              child: Column(
                children: [
                  for (final m in liste)
                    ListTile(
                      leading: Icon(m.estAdmin
                          ? Icons.admin_panel_settings_outlined
                          : Icons.person_outline),
                      title: Text(m.nom),
                      subtitle: Text([
                        m.libelleRole,
                        if (m.rejointLe != null) 'depuis le ${formatDateCourte(m.rejointLe!)}',
                      ].join(' · ')),
                      trailing: m.estAdmin
                          ? null
                          : IconButton(
                              tooltip: 'Retirer de l\'atelier',
                              icon: const Icon(Icons.person_remove_outlined),
                              onPressed: () => _retirer(context, ref, m),
                            ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => _inviter(context, ref),
            icon: const Icon(Icons.person_add_alt),
            label: const Text('Inviter un employé'),
          ),
          ...invitations.maybeWhen(
            orElse: () => const [],
            data: (liste) => liste.isEmpty
                ? const []
                : [
                    _titre(context, 'Codes pas encore utilisés'),
                    Card(
                      child: Column(
                        children: [
                          for (final i in liste)
                            ListTile(
                              leading: const Icon(Icons.vpn_key_outlined),
                              title: Text(afficherCode(i.code),
                                  style: const TextStyle(letterSpacing: 2)),
                              subtitle: Text(i.expiree(maintenant)
                                  ? 'Expiré'
                                  : 'Valable jusqu\'au ${formatDateCourte(i.expire)} '
                                      'à ${formatHeure(i.expire)}'),
                              trailing: IconButton(
                                tooltip: 'Annuler ce code',
                                icon: const Icon(Icons.close),
                                onPressed: () => _annuler(context, ref, i),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
          ),
          _titre(context, 'Ce téléphone'),
          OutlinedButton.icon(
            onPressed: () => _deconnecter(context, ref),
            icon: const Icon(Icons.logout),
            label: const Text('Se déconnecter de l\'atelier'),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Future<void> _inviter(BuildContext context, WidgetRef ref) async {
    final service = ref.read(serviceAtelierProvider);
    final inv = await _avecAttente(context, () => service.inviter(etat));
    ref.invalidate(invitationsAtelierProvider(etat.atelierId));
    if (inv == null || !context.mounted) return;
    await montrerInvitation(context, inv, etat.nomAtelier);
  }

  Future<void> _annuler(BuildContext context, WidgetRef ref, InvitationAtelier i) async {
    final service = ref.read(serviceAtelierProvider);
    await _avecAttente(context, () => service.annulerInvitation(i.code));
    ref.invalidate(invitationsAtelierProvider(etat.atelierId));
  }

  Future<void> _retirer(BuildContext context, WidgetRef ref, MembreAtelier m) async {
    final ok = await _confirmer(
      context,
      'Retirer ${m.nom} ?',
      'Son téléphone ne sera plus relié à l\'atelier. Vous pourrez l\'inviter à nouveau.',
      'Retirer',
    );
    if (!ok || !context.mounted) return;
    final service = ref.read(serviceAtelierProvider);
    await _avecAttente(context, () => service.retirerMembre(m.uid));
    ref.invalidate(membresAtelierProvider(etat.atelierId));
  }

  Future<void> _deconnecter(BuildContext context, WidgetRef ref) async {
    final ok = await _confirmer(
      context,
      'Se déconnecter ?',
      'Ce téléphone ne sera plus relié à l\'atelier. Les données restent sur le téléphone. '
          'Pour revenir : « Me connecter » avec votre e-mail et votre mot de passe.',
      'Se déconnecter',
    );
    if (!ok || !context.mounted) return;
    final service = ref.read(serviceAtelierProvider);
    await _avecAttente(context, service.quitter);
    rafraichirAtelier(ref);
  }
}

/// Affiche un code d'invitation en grand, avec un bouton pour l'envoyer.
Future<void> montrerInvitation(BuildContext context, InvitationAtelier inv, String nomAtelier) {
  final message = 'Pour rejoindre l\'atelier « $nomAtelier » sur Tail Pro : '
      'Paramètres › Atelier en ligne › Rejoindre avec un code, puis tapez le code '
      '${afficherCode(inv.code)} (valable jusqu\'au ${formatDateCourte(inv.expire)} '
      'à ${formatHeure(inv.expire)}).';
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Code d\'invitation'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SelectableText(
            afficherCode(inv.code),
            textAlign: TextAlign.center,
            style: Theme.of(ctx).textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 4,
                ),
          ),
          const SizedBox(height: 16),
          Text(
            'À taper sur le téléphone de l\'employé. Valable une seule fois, '
            'jusqu\'au ${formatDateCourte(inv.expire)} à ${formatHeure(inv.expire)}.',
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer')),
        FilledButton.icon(
          onPressed: () => SharePlus.instance.share(ShareParams(text: message)),
          icon: const Icon(Icons.share),
          label: const Text('Envoyer'),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------- Employé

class _VueEmploye extends ConsumerWidget {
  const _VueEmploye(this.etat);

  final EtatAtelier etat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: theme.colorScheme.primaryContainer,
          child: ListTile(
            leading: const Icon(Icons.cloud_done_outlined, size: 32),
            title: Text(etat.nomAtelier),
            subtitle: Text('Relié comme employé : ${etat.nom}'),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Sur ce téléphone, les prix, les paiements, les suppressions et les '
          'paramètres sont réservés au patron.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: () => _quitter(context, ref),
          icon: const Icon(Icons.logout),
          label: const Text('Quitter l\'atelier'),
        ),
      ],
    );
  }

  Future<void> _quitter(BuildContext context, WidgetRef ref) async {
    final ok = await _confirmer(
      context,
      'Quitter l\'atelier ?',
      'Ce téléphone ne sera plus relié à « ${etat.nomAtelier} ». '
          'Pour revenir, il faudra un nouveau code du patron.',
      'Quitter',
    );
    if (!ok || !context.mounted) return;
    final service = ref.read(serviceAtelierProvider);
    final fait = await _avecAttente(context, () async {
      await service.quitter();
      return true;
    });
    rafraichirAtelier(ref);
    if (fait == true && context.mounted) _snack(context, 'Vous avez quitté l\'atelier');
  }
}

// ---------------------------------------------------------------- Formulaires

/// Créer l'atelier, ou s'y reconnecter (patron, avec e-mail et mot de passe).
class CompteAtelierScreen extends ConsumerStatefulWidget {
  const CompteAtelierScreen({super.key, required this.creation});

  final bool creation;

  @override
  ConsumerState<CompteAtelierScreen> createState() => _CompteAtelierScreenState();
}

class _CompteAtelierScreenState extends ConsumerState<CompteAtelierScreen> {
  final _form = GlobalKey<FormState>();
  late final _nomAtelier =
      TextEditingController(text: ref.read(parametresProvider).value?.nomAtelier ?? '');
  late final _nom = TextEditingController(text: ref.read(sessionProvider)?.nom ?? '');
  final _email = TextEditingController();
  final _motDePasse = TextEditingController();
  bool _voir = false;

  @override
  void dispose() {
    _nomAtelier.dispose();
    _nom.dispose();
    _email.dispose();
    _motDePasse.dispose();
    super.dispose();
  }

  Future<void> _valider() async {
    if (!_form.currentState!.validate()) return;
    final service = ref.read(serviceAtelierProvider);
    final etat = await _avecAttente(
      context,
      () => widget.creation
          ? service.creerAtelier(
              nomAtelier: _nomAtelier.text,
              nom: _nom.text,
              email: _email.text,
              motDePasse: _motDePasse.text,
            )
          : service.connecterPatron(email: _email.text, motDePasse: _motDePasse.text),
    );
    if (etat == null || !mounted) return;
    rafraichirAtelier(ref);
    _snack(context, widget.creation
        ? 'Atelier « ${etat.nomAtelier} » créé'
        : 'Connecté à « ${etat.nomAtelier} »');
    Navigator.pop(context);
  }

  Future<void> _oublie() async {
    final erreur = verifierEmail(_email.text);
    if (erreur != null) {
      _snack(context, 'Tapez d\'abord votre e-mail ci-dessus.');
      return;
    }
    final service = ref.read(serviceAtelierProvider);
    final fait = await _avecAttente(context, () async {
      await service.motDePasseOublie(_email.text);
      return true;
    });
    if (fait == true && mounted) {
      _snack(context, 'E-mail envoyé à ${_email.text.trim()} : suivez le lien pour '
          'choisir un nouveau mot de passe.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final creation = widget.creation;
    String? obligatoire(String? v) => (v ?? '').trim().isEmpty ? 'Obligatoire' : null;
    return Scaffold(
      appBar: AppBar(title: Text(creation ? 'Créer l\'atelier en ligne' : 'Me connecter')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (creation) ...[
              TextFormField(
                controller: _nomAtelier,
                decoration: const InputDecoration(labelText: 'Nom de l\'atelier *'),
                textCapitalization: TextCapitalization.words,
                validator: obligatoire,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nom,
                decoration: const InputDecoration(
                  labelText: 'Votre nom *',
                  helperText: 'Vu par vos employés',
                ),
                textCapitalization: TextCapitalization.words,
                validator: obligatoire,
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'E-mail *'),
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              validator: verifierEmail,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _motDePasse,
              obscureText: !_voir,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: creation ? 'Choisissez un mot de passe *' : 'Mot de passe *',
                helperText: creation ? 'Au moins 6 caractères. Notez-le bien.' : null,
                suffixIcon: IconButton(
                  tooltip: _voir ? 'Cacher' : 'Afficher',
                  icon: Icon(_voir ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _voir = !_voir),
                ),
              ),
              validator: verifierMotDePasse,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _valider,
              child: Text(creation ? 'Créer l\'atelier' : 'Me connecter'),
            ),
            if (!creation)
              TextButton(onPressed: _oublie, child: const Text('Mot de passe oublié ?')),
            if (creation) ...[
              const SizedBox(height: 12),
              Text(
                'Ce téléphone devient celui du patron. Il faut Internet pour cette étape.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Employé : rejoindre l'atelier avec le code donné par le patron.
class RejoindreAtelierScreen extends ConsumerStatefulWidget {
  const RejoindreAtelierScreen({super.key});

  @override
  ConsumerState<RejoindreAtelierScreen> createState() => _RejoindreAtelierScreenState();
}

class _RejoindreAtelierScreenState extends ConsumerState<RejoindreAtelierScreen> {
  final _form = GlobalKey<FormState>();
  late final _nom = TextEditingController(text: ref.read(sessionProvider)?.nom ?? '');
  final _code = TextEditingController();

  @override
  void dispose() {
    _nom.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _valider() async {
    if (!_form.currentState!.validate()) return;
    final ok = await _confirmer(
      context,
      'Rejoindre comme employé ?',
      'Sur ce téléphone, les prix, les paiements, les suppressions et les paramètres '
          'seront réservés au patron.',
      'Rejoindre',
    );
    if (!ok || !mounted) return;
    final service = ref.read(serviceAtelierProvider);
    final etat = await _avecAttente(
      context,
      () => service.rejoindre(code: _code.text, nom: _nom.text),
    );
    if (etat == null || !mounted) return;
    rafraichirAtelier(ref);
    _snack(context, 'Bienvenue dans l\'atelier « ${etat.nomAtelier} »');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Rejoindre un atelier')),
        body: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                controller: _code,
                decoration: const InputDecoration(labelText: 'Code reçu du patron *'),
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                enableSuggestions: false,
                style: const TextStyle(fontSize: 24, letterSpacing: 4),
                validator: verifierFormeCode,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _nom,
                decoration: const InputDecoration(
                  labelText: 'Votre nom *',
                  helperText: 'Vu par le patron',
                ),
                textCapitalization: TextCapitalization.words,
                validator: (v) => (v ?? '').trim().isEmpty ? 'Obligatoire' : null,
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: _valider, child: const Text('Rejoindre')),
              const SizedBox(height: 12),
              Text(
                'Il faut Internet pour cette étape.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      );
}
