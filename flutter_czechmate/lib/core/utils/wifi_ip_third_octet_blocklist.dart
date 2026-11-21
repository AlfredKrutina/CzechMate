/// Parses a comma-separated list of third-octet filters (0…255).
///
/// Example: `88` blocks addresses shaped like `192.168.88.*`. Blank segments
/// are skipped. Tokens that are not integers, or that fall outside 0…255,
/// are dropped. Duplicates collapse because the result is a [Set]. Does not
/// throw.
Set<int> parseWifiBlockedThirdOctetsCsv(String csv) {
  final out = <int>{};
  for (final part in csv.split(',')) {
    final t = part.trim();
    if (t.isEmpty) continue;
    final v = int.tryParse(t);
    if (v != null && v >= 0 && v <= 255) {
      out.add(v);
    }
  }
  return out;
}

/// Third octet of a dotted IPv4 address, or null when [host] is not IPv4.
///
/// Accepts `a.b.c.d` with each octet in 0…255. Surrounding brackets are
/// stripped first, so an IPv6 literal stays non-IPv4 and returns null.
/// Hostnames and empty strings return null. Does not throw.
int? parseIpv4ThirdOctet(String host) {
  var h = host.trim();
  if (h.isEmpty) return null;
  if (h.startsWith('[') && h.endsWith(']')) {
    h = h.substring(1, h.length - 1);
  }
  final parts = h.split('.');
  if (parts.length != 4) return null;
  for (final p in parts) {
    final v = int.tryParse(p);
    if (v == null || v < 0 || v > 255) return null;
  }
  return int.parse(parts[2]);
}

/// True when [host] is an IPv4 address whose third octet is in [blockedThirdOctets].
///
/// An empty block list returns false. Hostnames, IPv6, and other non-IPv4
/// strings return false because [parseIpv4ThirdOctet] yields null. Does not
/// throw.
bool wifiIpv4ThirdOctetIsBlocked(String host, Set<int> blockedThirdOctets) {
  if (blockedThirdOctets.isEmpty) return false;
  final third = parseIpv4ThirdOctet(host);
  if (third == null) return false;
  return blockedThirdOctets.contains(third);
}
