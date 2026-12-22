import '../core/format.dart';
import '../models/commande.dart';
import '../models/paiement.dart';
import '../models/parametres.dart';

/// Reçu envoyé au client par WhatsApp (les étoiles y mettent le texte en gras).
String texteRecu(Commande c, List<Paiement> paiements, Parametres atelier) {
  final verse = paiements.fold<int>(0, (s, p) => s + p.montant);
  final reste = c.prixTotal - verse;
  return [
    '*${atelier.nomAtelier}*',
    if (atelier.telephone.isNotEmpty) 'Tél. : ${atelier.telephone}',
    '',
    '*REÇU* · Commande n° ${c.id}',
    'Client : ${c.clientNom}',
    if (c.modelesNoms.isNotEmpty) 'Modèle : ${c.modelesNoms}',
    'Quantité : ${c.quantite}',
    '',
    'Paiements reçus :',
    for (final p in paiements)
      p.moyen == MoyenPaiement.reprise
          ? '- Déjà versé : ${formatFcfa(p.montant)}'
          : '- ${formatDateCourte(p.date)} : ${formatFcfa(p.montant)} (${p.moyen.libelle})',
    '',
    // Sans prix fixé, ni prix ni reste : ils seraient faux.
    if (c.prixTotal > 0) 'Prix total : ${formatFcfa(c.prixTotal)}',
    'Total versé : ${formatFcfa(verse)}',
    if (c.prixTotal > 0)
      reste > 0 ? '*Reste à payer : ${formatFcfa(reste)}*' : '*Commande entièrement payée*',
    if (!c.statut.termine) 'Livraison prévue : ${formatDate(c.dateRdv)}',
    '',
    'Merci de votre confiance !',
  ].join('\n');
}
