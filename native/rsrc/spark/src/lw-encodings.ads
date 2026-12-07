with Lw.Rows; use Lw.Rows;

package Lw.Encodings with
  Pure,
  Always_Terminates
is

   type Encoding is (Windows_1252, Shift_Jis, Gbk, Big5, Euc_Kr, Utf_8);

   type Basis is (Plain_Ascii, Region, Platform, Font, Detected);

   subtype Double_Byte is Encoding range Shift_Jis .. Euc_Kr;

   subtype Tally is Big range 0 .. 2 ** 40;

   type Tallies is array (Double_Byte) of Tally;

   type Votes is record
      Any_High : Boolean;
      Utf_8    : Tally;
      Texts    : Tallies;
      Telling  : Tallies;
   end record;

   No_Votes : constant Votes := (Any_High => False, Utf_8 => 0, Texts => [others => 0], Telling => [others => 0]);

   procedure Add (V : in out Votes; Pool : Byte_Array; S : Span) with
     Pre => Pool'First = 0;

   procedure Verdict (V : Votes; E : out Encoding; B : out Basis);

   function Best (V : Votes) return Tally is
     (Tally'Max (V.Utf_8, Tally'Max (Tally'Max (V.Texts (Shift_Jis), V.Texts (Gbk)), Tally'Max (V.Texts (Big5), V.Texts (Euc_Kr)))));

   function Told (V : Votes; D : Double_Byte) return Natural is (if V.Texts (D) = Best (V) and then V.Telling (D) /= 0 then 1 else 0);

   function Contested (V : Votes) return Boolean is
     (V.Any_High and then Best (V) /= 0 and then V.Utf_8 /= Best (V)
      and then Told (V, Shift_Jis) + Told (V, Gbk) + Told (V, Big5) + Told (V, Euc_Kr) > 1);

   function Valid_Utf_8 (Pool : Byte_Array; First : Big; Len : Big) return Boolean with
     Pre => Pool'First = 0 and then Fits (Pool'Length, First, Len);

end Lw.Encodings;
