{ KorgScreenLibrary - common compiler settings.
  Included at the top of every unit of the library. }
{$mode objfpc}{$H+}
{$modeswitch advancedrecords}
{$pointermath on}
{$inline on}
{ Hot pixel loops perform their own explicit bounds validation; range and
  overflow checks are disabled unless KS_DEBUG is defined. All size
  arithmetic on untrusted values is done with Int64/QWord and checked
  explicitly (see KorgScreenTypes.KSCheckedArea). }
{$IFNDEF KS_DEBUG}
  {$R-}{$Q-}
{$ENDIF}
