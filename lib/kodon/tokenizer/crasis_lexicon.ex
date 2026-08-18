defmodule Kodon.Tokenizer.CrasisLexicon do
  @moduledoc """
  Lexicon of known Ancient Greek crasis forms.

  Crasis merges two words into one, marking the junction with a coronis that
  is graphemically identical to a smooth breathing — in real digitized Greek
  text (NFC-normalized, precomposed accented letters, as virtually all Perseus
  and TEI corpora use) there is no separate "coronis codepoint" to look for;
  the coronis is just an ordinary precomposed breathing on a base letter, the
  same as any other word's own breathing. Because of that, classification
  can't work by detecting a special mark — it works by fully stripping every
  word's diacritics (accents, breathings, iota subscript, and any lingering
  apostrophe-like mark) down to bare base letters and checking whether *that*
  matches a known crasis form's own bare-letter form. This is safe because a
  fused crasis form's stripped letter sequence doesn't collide with any
  ordinary single word — crasis fuses two words into one token, so its bare
  letters aren't a real lexeme on their own.

  ## Lookup strategy

  `crasis?/1` normalizes its input before lookup:

    1. Lowercase via `String.downcase/1`.
    2. Strip all combining diacritics (accents, breathings, iota subscript).
    3. Strip any literal apostrophe-like mark (U+02BC and friends), in case
       the input already has one explicitly.

  This keeps the lexicon compact: one entry covers all accentual variants of
  the same crasis form (e.g. `κἀγώ` and `κἀγω` both match `καγω`).

  ## Extending the lexicon

  Add entries to `@crasis_forms` as bare downcased base-letter strings, with
  no accents, breathings, or apostrophe — the normalization step reduces any
  input to this same bare form before comparison.

  Primary sources for crasis forms:
    - Smyth, *Greek Grammar* §§ 62–68
    - Kühner–Blass, *Ausführliche Grammatik* I §iii
    - Attestations in LSJ headwords
  """

  # ---------------------------------------------------------------------------
  # Known crasis forms (downcased, diacritics and any coronis mark stripped).
  #
  # Common contractions of καί, τό/τά/τοί/ταί, ὁ/ἡ, ἐγώ, εἰ, and ἐκεῖ.
  # ---------------------------------------------------------------------------

  @crasis_forms MapSet.new([
                  # καί + ἐγώ / ἐμοί / ἐμέ
                  "καγω",
                  "καγωγε",
                  "καμοι",
                  "καμε",
                  # καί + article forms
                  # καί + ὁ ἕτερος (contracted chain)
                  "καθατερος",
                  # καί + ἄλλα
                  "καλλα",
                  # καί + ἔπειτα
                  "καπειτα",
                  # καί + εἶτα
                  "κατα",
                  # τό / τά + ἄλλα / ἄλλο / ἐναντία etc.
                  # τά + ἄλλα
                  "ταλλα",
                  # τό + ἄλλο
                  "ταλλο",
                  # τά + ἐναντία
                  "ταναντια",
                  # τῷ + ἀνδρί
                  "τανδρι",
                  # τοῦ + ἀνδρός
                  "τανδρος",
                  # τῷ + ἀνθρώπῳ
                  "τανθρωπω",
                  # τό + ἄρα
                  "ταρα",
                  # τό + αὐτό
                  "ταυτο",
                  # τόν + αὐτόν
                  "ταυτον",
                  # τῆς + αὐτῆς
                  "ταυτης",
                  # τοῖς + αὐτοῖς
                  "ταυτοις",
                  # τά + αὐτά
                  "ταυτα",
                  # ὁ / ἡ + ἕτερος family
                  # τό + ἕτερον
                  "θατερον",
                  # ὁ + ἕτερος
                  "θατερος",
                  # ἡ + ἑτέρα
                  "θατερα",
                  # τοῖς + ἑτέροις
                  "θατεροις",
                  # εἰ + ἄν  (= ἐάν, written as crasis in some mss.)
                  "εαν",
                  # ἐκεῖ + σε (rare)
                  "εκεισε",
                  # ὦ + ἄγαθε (exclamative crasis)
                  "ωγαθε",
                  "ωγαθον"
                ])

  # ---------------------------------------------------------------------------
  # Public API
  # ---------------------------------------------------------------------------

  @doc """
  Returns `true` if `word` is a known crasis form, `false` otherwise.

  `word` is normalized (lowercased, diacritics and any apostrophe-like mark
  stripped) before lookup, so both an ordinary precomposed Greek spelling
  (`"κἀγώ"`) and an explicitly coronis-marked spelling (`"κʼαγω"`) resolve to
  the same lookup key and match identically.

  ## Examples

      iex> Kodon.Tokenizer.CrasisLexicon.crasis?("κἀγώ")
      true

      iex> Kodon.Tokenizer.CrasisLexicon.crasis?("τἄλλα")
      true

      iex> Kodon.Tokenizer.CrasisLexicon.crasis?("κʼαγω")
      true

      iex> Kodon.Tokenizer.CrasisLexicon.crasis?("εἶπεν")
      false
  """
  @spec crasis?(String.t()) :: boolean()
  def crasis?(word) when is_binary(word) do
    word
    |> normalize_for_lookup()
    |> then(&MapSet.member?(@crasis_forms, &1))
  end

  @doc """
  Returns the full set of known crasis forms (in lookup-normalized form).

  Intended for testing and inspection; prefer `crasis?/1` for classification.
  """
  def all, do: @crasis_forms

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  # Lowercase and strip every combining diacritic (accents, breathings, iota
  # subscript) plus any literal apostrophe-like mark, down to bare base
  # letters.
  #
  # Unicode combining characters used in polytonic Greek:
  #   ̀-ͯ  Combining Diacritical Marks (accents, breathings)
  #   ᷀-᷿  Combining Diacritical Marks Supplement
  #   ͅ         COMBINING GREEK YPOGEGRAMMENI (iota subscript)
  #
  # We decompose to NFD first so that precomposed letters (e.g. ά U+03AC, or
  # a breathing letter like ἀ U+1F00) split into base + combining marks, then
  # strip the combiners, then recompose to NFC. Apostrophe-like marks (see
  # Kodon.Tokenizer.Normalizer's @apostrophe_variants plus the canonical
  # U+02BC) are spacing modifier letters, not combining marks, so they
  # survive NFD/strip and are removed in a separate pass.

  # The "u" option is required: without it Erlang's :re (PCRE) matches these
  # multi-byte UTF-8 ranges byte-by-byte instead of by codepoint, so the
  # range boundaries below would be meaningless.
  @diacritic_pattern Regex.compile!(
                       "[" <>
                         "\u0300-\u036F" <>
                         "\u1DC0-\u1DFF" <>
                         "\u0345" <>
                         "]",
                       "u"
                     )

  # U+0027 APOSTROPHE, U+2019 RIGHT SINGLE QUOTATION MARK,
  # U+02BC MODIFIER LETTER APOSTROPHE, U+02BD MODIFIER LETTER REVERSED COMMA,
  # U+1FBD GREEK KORONIS, U+1FBF GREEK PSILI.
  @apostrophe_like_pattern Regex.compile!(
                             "[" <>
                               "\u0027" <>
                               "\u2019" <>
                               "\u02BC" <>
                               "\u02BD" <>
                               "\u1FBD" <>
                               "\u1FBF" <>
                               "]",
                             "u"
                           )

  defp normalize_for_lookup(word) do
    word
    |> String.downcase()
    |> String.normalize(:nfd)
    |> String.replace(@diacritic_pattern, "")
    |> String.normalize(:nfc)
    |> String.replace(@apostrophe_like_pattern, "")
  end
end
