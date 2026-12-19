{ KorgInputLibrary - common compiler settings.
  Included at the top of every unit of the library. }
{$mode objfpc}{$H+}
{$modeswitch advancedrecords}
{$pointermath on}
{$inline on}
{ Decoders validate every value read from untrusted input explicitly.
  Range/overflow checks are enabled only when KI_DEBUG is defined. }
{$IFNDEF KI_DEBUG}
  {$R-}{$Q-}
{$ENDIF}
