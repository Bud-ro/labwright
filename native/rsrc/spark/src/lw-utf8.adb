with Lw.Code_Page_Data; use Lw.Code_Page_Data;

package body Lw.Utf8 is

   First_High : constant U8 := 16#80#;

   Sjis_Single_Last    : constant U8 := 16#80#;
   Sjis_Halfwidth_Low  : constant U8 := 16#a1#;
   Sjis_Halfwidth_High : constant U8 := 16#df#;
   Sjis_Halfwidth_Base : constant U32 := 16#ff61#;
   Sjis_Low_Lead_Low   : constant U8 := 16#81#;
   Sjis_Low_Lead_High  : constant U8 := 16#9f#;
   Sjis_High_Lead_Low  : constant U8 := 16#e0#;
   Sjis_High_Lead_High : constant U8 := 16#fc#;
   Sjis_High_Lead_Base : constant U8 := 16#c1#;
   Sjis_High_Trail_Low : constant U8 := 16#80#;
   Sjis_High_Trail_End : constant U8 := 16#fc#;
   Sjis_Trails         : constant := 188;
   Sjis_Private_Low    : constant := 8836;
   Sjis_Private_High   : constant := 10715;
   Private_Use_Base    : constant U32 := 16#e000#;

   Low_Trail_Low  : constant U8 := 16#40#;
   Low_Trail_High : constant U8 := 16#7e#;
   Wide_Lead_Low  : constant U8 := 16#81#;
   Wide_Lead_High : constant U8 := 16#fe#;
   Trail_After    : constant U8 := 1;

   Gbk_Euro_Byte  : constant U8 := 16#80#;
   Euro           : constant U32 := 16#20ac#;
   Gbk_Trail_High : constant U8 := 16#fe#;
   Gbk_Trails     : constant := 190;

   Big5_Lead_Low   : constant U8 := 16#a1#;
   Big5_Lead_High  : constant U8 := 16#f9#;
   Big5_Trail_Low  : constant U8 := 16#a1#;
   Big5_Trail_High : constant U8 := 16#fe#;
   Big5_Trail_Base : constant U8 := 16#62#;
   Big5_Trails     : constant := 157;

   Euc_Kr_Trail_Low  : constant U8 := 16#41#;
   Euc_Kr_Trail_High : constant U8 := 16#fe#;
   Euc_Kr_Trails     : constant := 190;

   One_Byte_Last   : constant U32 := 16#7f#;
   Two_Byte_Last   : constant U32 := 16#7ff#;
   Three_Byte_Last : constant U32 := 16#ffff#;
   Code_Point_Last : constant U32 := 16#10ffff#;
   Surrogate_Low   : constant U32 := 16#d800#;
   Surrogate_High  : constant U32 := 16#dfff#;
   Two_Byte_Lead   : constant U32 := 16#c0#;
   Three_Byte_Lead : constant U32 := 16#e0#;
   Four_Byte_Lead  : constant U32 := 16#f0#;
   Continuation    : constant U32 := 16#80#;
   Payload_Bits    : constant := 6;
   Payload         : constant U32 := 2 ** Payload_Bits;

   type Page is (Shift_Jis_Page, Gbk_Page, Big5_Page, Euc_Kr_Page, Windows_1252_Page);

   function First_Of (P : Page) return Natural is
     (case P is
        when Shift_Jis_Page    => Shift_Jis_First,
        when Gbk_Page          => Gbk_First,
        when Big5_Page         => Big5_First,
        when Euc_Kr_Page       => Euc_Kr_First,
        when Windows_1252_Page => Windows_1252_First);

   function Count_Of (P : Page) return Natural is
     (case P is
        when Shift_Jis_Page    => Shift_Jis_Count,
        when Gbk_Page          => Gbk_Count,
        when Big5_Page         => Big5_Count,
        when Euc_Kr_Page       => Euc_Kr_Count,
        when Windows_1252_Page => Windows_1252_Count);

   function At_Of (P : Page) return Natural is
     (case P is
        when Shift_Jis_Page    => Shift_Jis_At,
        when Gbk_Page          => Gbk_At,
        when Big5_Page         => Big5_At,
        when Euc_Kr_Page       => Euc_Kr_At,
        when Windows_1252_Page => Windows_1252_At);

   function Digit (C : Character) return U32 is
     (if Character'Pos (C) in Character'Pos (First_Digit) .. Character'Pos (First_Digit) + Radix - 1
      then U32 (Character'Pos (C) - Character'Pos (First_Digit))
      else 0);

   function Word (K : Natural) return U32 with
     Pre => K < Word_Count
   is
      Part    : constant Part_Index := K / Part_Words + 1;
      At_Char : constant Natural := (K mod Part_Words) * Word_Chars;
      Value   : U32 := 0;
   begin
      for C in 1 .. Word_Chars loop
         Value := Value * Radix + Digit (Char_At (Part, At_Char + C));
      end loop;
      return Value;
   end Word;

   procedure Lookup (P : Page; Pointer : Natural; Code : out U32; Found : out Boolean) is
   begin
      Code := 0;
      Found := False;
      if Pointer < First_Of (P) or else Pointer - First_Of (P) >= Count_Of (P) then
         return;
      end if;
      Code := Word (At_Of (P) + Pointer - First_Of (P));
      if Code = 0 then
         Code := Wide_Code_Point (At_Of (P), Pointer);
      end if;
      Found := Code /= 0;
   end Lookup;

   subtype Step_Len is Big range 1 .. 2;

   type Step is record
      Code  : U32;
      Len   : Step_Len;
      Found : Boolean;
   end record;

   Missing : constant Step := (Code => 0, Len => 1, Found => False);

   function Single (B : U8) return Step is ((Code => U32 (B), Len => 1, Found => True));

   function Looked (P : Page; Pointer : Natural; Len : Step_Len) return Step is
      Code  : U32;
      Found : Boolean;
   begin
      Lookup (P, Pointer, Code, Found);
      return (Code => Code, Len => Len, Found => Found);
   end Looked;

   function Step_Shift_Jis (B : U8; Has_Trail : Boolean; T : U8) return Step is
      Lead_Base : U8;
      Trail     : Natural;
      Pointer   : Natural;
   begin
      if B <= Sjis_Single_Last then
         return Single (B);
      elsif B in Sjis_Halfwidth_Low .. Sjis_Halfwidth_High then
         return (Code => Sjis_Halfwidth_Base + U32 (B - Sjis_Halfwidth_Low), Len => 1, Found => True);
      elsif B in Sjis_Low_Lead_Low .. Sjis_Low_Lead_High then
         Lead_Base := Sjis_Low_Lead_Low;
      elsif B in Sjis_High_Lead_Low .. Sjis_High_Lead_High then
         Lead_Base := Sjis_High_Lead_Base;
      else
         return Missing;
      end if;
      if not Has_Trail then
         return Missing;
      elsif T in Low_Trail_Low .. Low_Trail_High then
         Trail := Natural (T - Low_Trail_Low);
      elsif T in Sjis_High_Trail_Low .. Sjis_High_Trail_End then
         Trail := Natural (T - Low_Trail_Low - Trail_After);
      else
         return Missing;
      end if;
      Pointer := Natural (B - Lead_Base) * Sjis_Trails + Trail;
      if Pointer in Sjis_Private_Low .. Sjis_Private_High then
         return (Code => Private_Use_Base + U32 (Pointer - Sjis_Private_Low), Len => 2, Found => True);
      end if;
      return Looked (Shift_Jis_Page, Pointer, 2);
   end Step_Shift_Jis;

   function Step_Gbk (B : U8; Has_Trail : Boolean; T : U8) return Step is
      Trail : Natural;
   begin
      if B < First_High then
         return Single (B);
      elsif B = Gbk_Euro_Byte then
         return (Code => Euro, Len => 1, Found => True);
      elsif B not in Wide_Lead_Low .. Wide_Lead_High or else not Has_Trail then
         return Missing;
      elsif T in Low_Trail_Low .. Low_Trail_High then
         Trail := Natural (T - Low_Trail_Low);
      elsif T in First_High .. Gbk_Trail_High then
         Trail := Natural (T - Low_Trail_Low - Trail_After);
      else
         return Missing;
      end if;
      return Looked (Gbk_Page, Natural (B - Wide_Lead_Low) * Gbk_Trails + Trail, 2);
   end Step_Gbk;

   function Step_Big5 (B : U8; Has_Trail : Boolean; T : U8) return Step is
      Trail : Natural;
   begin
      if B < First_High then
         return Single (B);
      elsif B not in Big5_Lead_Low .. Big5_Lead_High or else not Has_Trail then
         return Missing;
      elsif T in Low_Trail_Low .. Low_Trail_High then
         Trail := Natural (T - Low_Trail_Low);
      elsif T in Big5_Trail_Low .. Big5_Trail_High then
         Trail := Natural (T - Big5_Trail_Base);
      else
         return Missing;
      end if;
      return Looked (Big5_Page, Natural (B - Wide_Lead_Low) * Big5_Trails + Trail, 2);
   end Step_Big5;

   function Step_Euc_Kr (B : U8; Has_Trail : Boolean; T : U8) return Step is
   begin
      if B < First_High then
         return Single (B);
      elsif B not in Wide_Lead_Low .. Wide_Lead_High or else not Has_Trail
        or else T not in Euc_Kr_Trail_Low .. Euc_Kr_Trail_High
      then
         return Missing;
      end if;
      return Looked (Euc_Kr_Page, Natural (B - Wide_Lead_Low) * Euc_Kr_Trails + Natural (T - Euc_Kr_Trail_Low), 2);
   end Step_Euc_Kr;

   function Step_Windows_1252 (B : U8) return Step is
     (if B < First_High then Single (B) else Looked (Windows_1252_Page, Natural (B - First_High), 1));

   function Step_Of (E : Encoding; B : U8; Has_Trail : Boolean; T : U8) return Step is
     (case E is
        when Shift_Jis              => Step_Shift_Jis (B, Has_Trail, T),
        when Gbk                    => Step_Gbk (B, Has_Trail, T),
        when Big5                   => Step_Big5 (B, Has_Trail, T),
        when Euc_Kr                 => Step_Euc_Kr (B, Has_Trail, T),
        when Windows_1252 | Utf_8   => Step_Windows_1252 (B));

   function Code_Len (Code : U32) return Big is
     (if Code <= One_Byte_Last then 1
      elsif Code <= Two_Byte_Last then 2
      elsif Code <= Three_Byte_Last then (if Code in Surrogate_Low .. Surrogate_High then 0 else 3)
      elsif Code <= Code_Point_Last then 4
      else 0);

   function Lead_Of (Len : Big) return U32 is
     (case Len is
        when 2      => Two_Byte_Lead,
        when 3      => Three_Byte_Lead,
        when 4      => Four_Byte_Lead,
        when others => 0);

   type Put_Result is (Put, Invalid, Full);

   procedure Put_Code (Code : U32; Into : in out Byte_Array; Used : in out Length; Result : out Put_Result) with
     Pre  => Into'First = 0 and then Used <= Into'Length,
     Post => Used <= Into'Length and then Used >= Used'Old
   is
      N    : constant Big := Code_Len (Code);
      Rest : U32 := Code;
   begin
      if N = 0 then
         Result := Invalid;
         return;
      end if;
      if N > Into'Length - Used then
         Result := Full;
         return;
      end if;
      for K in reverse 1 .. N - 1 loop
         Into (Used + K) := U8 (Continuation + Rest mod Payload);
         Rest := Rest / Payload;
      end loop;
      Into (Used) := U8 ((Lead_Of (N) + Rest) mod U8_Modulus);
      Used := Used + N;
      Result := Put;
   end Put_Code;

   procedure Copy (Pool : Byte_Array; First : Big; Len : Big; Into : in out Byte_Array; Used : in out Length;
                   Result : out Put_Result)
   with
     Pre  => Pool'First = 0 and then Into'First = 0 and then Used <= Into'Length and then Fits (Pool'Length, First, Len),
     Post => Used <= Into'Length and then Used >= Used'Old
   is
   begin
      if Len > Into'Length - Used then
         Result := Full;
         return;
      end if;
      for K in 0 .. Len - 1 loop
         Into (Used + K) := Pool (First + K);
      end loop;
      Used := Used + Len;
      Result := Put;
   end Copy;

   procedure Decode
     (E : Encoding; Pool : Byte_Array; First : Big; Len : Big; Into : in out Byte_Array; Used : in out Length;
      Result : out Put_Result)
   with
     Pre  => Pool'First = 0 and then Into'First = 0 and then Used <= Into'Length and then Fits (Pool'Length, First, Len),
     Post => Used <= Into'Length and then Used >= Used'Old
   is
      Start : constant Length := Used;
      I     : Big := 0;
      S     : Step;
   begin
      Result := Put;
      if E = Utf_8 then
         if Valid_Utf_8 (Pool, First, Len) then
            Copy (Pool, First, Len, Into, Used, Result);
         else
            Result := Invalid;
         end if;
         return;
      end if;
      while I < Len loop
         pragma Loop_Invariant (I in 0 .. Len - 1 and then Used in Start .. Into'Length);
         pragma Loop_Variant (Increases => I);
         S := Step_Of (E, Pool (First + I), I + 1 < Len, (if I + 1 < Len then Pool (First + I + 1) else 0));
         if not S.Found or else S.Len > Len - I then
            Result := Invalid;
         else
            Put_Code (S.Code, Into, Used, Result);
         end if;
         if Result /= Put then
            Used := Start;
            return;
         end if;
         I := I + S.Len;
      end loop;
   end Decode;

   function Has_High (Pool : Byte_Array; S : Span) return Boolean is
   begin
      for K in Big (S.First) .. Big (S.First) + Big (S.Len) - 1 loop
         if Pool (K) >= First_High then
            return True;
         end if;
      end loop;
      return False;
   end Has_High;

   procedure Convert
     (E        : Encoding;
      Pool     : Byte_Array;
      Source   : Span;
      Into     : in out Byte_Array;
      Used     : in out Length;
      Result   : out Outcome)
   is
      First : constant Big := Big (Source.First);
      Len   : constant Big := Big (Source.Len);
      Done  : Put_Result;
   begin
      Decode (E, Pool, First, Len, Into, Used, Done);
      if Done = Put then
         Result := Read;
         return;
      end if;
      if Done = Invalid then
         Decode (Windows_1252, Pool, First, Len, Into, Used, Done);
      end if;
      Result := (if Done = Full then No_Room else Fell_Back);
   end Convert;

end Lw.Utf8;
