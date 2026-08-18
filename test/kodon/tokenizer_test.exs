defmodule Kodon.TokenizerTest do
  use ExUnit.Case, async: true

  doctest Kodon.Tokenizer
  doctest Kodon.Tokenizer.Normalizer
  doctest Kodon.Tokenizer.Scanner
  doctest Kodon.Tokenizer.Classifier
  doctest Kodon.Tokenizer.CrasisLexicon
end
