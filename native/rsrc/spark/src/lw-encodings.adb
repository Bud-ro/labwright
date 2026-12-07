package body Lw.Encodings is

   First_High      : constant U8 := 16#80#;
   First_Printable : constant U8 := 16#20#;
   Tab             : constant U8 := 16#09#;
   Line_Feed       : constant U8 := 16#0a#;
   Carriage_Return : constant U8 := 16#0d#;

   function Lead (E : Double_Byte; B : U8) return Boolean is
     (case E is
        when Shift_Jis => B in 16#81# .. 16#9f# | 16#e0# .. 16#fc#,
        when others    => B in 16#81# .. 16#fe#);

   function Trail (E : Double_Byte; B : U8) return Boolean is
     (case E is
        when Shift_Jis => B in 16#40# .. 16#7e# | 16#80# .. 16#fc#,
        when Gbk       => B in 16#40# .. 16#7e# | 16#80# .. 16#fe#,
        when Big5      => B in 16#40# .. 16#7e# | 16#a1# .. 16#fe#,
        when Euc_Kr    => B in 16#41# .. 16#5a# | 16#61# .. 16#7a# | 16#81# .. 16#fe#);

   function Single (E : Double_Byte; B : U8) return Boolean is (E = Shift_Jis and then B in 16#a1# .. 16#df#);

   function Telling_Pair (E : Double_Byte; A : U8; B : U8) return Boolean is
     (case E is
        when Shift_Jis => A in 16#81# .. 16#9f# and then B in 16#40# .. 16#fc#,
        when Gbk       => A in 16#a1# .. 16#f7# and then B in 16#a1# .. 16#fe#,
        when Big5      => A in 16#a1# .. 16#f9# and then B in 16#40# .. 16#7e#,
        when Euc_Kr    => False);

   procedure Reads_As
     (E : Double_Byte; Pool : Byte_Array; First : Big; Len : Big; Reads : out Boolean; Telling : out Tally)
   with
     Pre => Pool'First = 0 and then Fits (Pool'Length, First, Len)
   is
      I : Big := 0;
      B : U8;
   begin
      Reads := False;
      Telling := 0;
      while I < Len loop
         pragma Loop_Invariant (I in 0 .. Len - 1 and then Telling <= I);
         pragma Loop_Variant (Increases => I);
         B := Pool (First + I);
         if B < First_High or else Single (E, B) then
            I := I + 1;
         else
            if not Lead (E, B) or else I + 1 >= Len or else not Trail (E, Pool (First + I + 1)) then
               Telling := 0;
               return;
            end if;
            if Telling_Pair (E, B, Pool (First + I + 1)) then
               Telling := Telling + 1;
            end if;
            I := I + 2;
         end if;
      end loop;
      Reads := True;
   end Reads_As;

   function Is_Binary (Pool : Byte_Array; First : Big; Len : Big) return Boolean is
     (Pool'First = 0 and then (for some K in First .. First + Len - 1 =>
        Pool (K) < First_Printable and then Pool (K) not in Tab | Line_Feed | Carriage_Return))
   with Pre => Pool'First = 0 and then Fits (Pool'Length, First, Len);

   function Has_High (Pool : Byte_Array; First : Big; Len : Big) return Boolean is
     (Pool'First = 0 and then (for some K in First .. First + Len - 1 => Pool (K) >= First_High))
   with Pre => Pool'First = 0 and then Fits (Pool'Length, First, Len);

   function Has_High_Pair (Pool : Byte_Array; First : Big; Len : Big) return Boolean is
     (Pool'First = 0 and then (for some K in First .. First + Len - 2 => Pool (K) >= First_High
       and then Pool (K + 1) >= First_High))
   with Pre => Pool'First = 0 and then Fits (Pool'Length, First, Len);

   function Continuation (B : U8) return Boolean is (B in 16#80# .. 16#bf#);

   function Valid_Utf_8 (Pool : Byte_Array; First : Big; Len : Big) return Boolean with
     Pre => Pool'First = 0 and then Fits (Pool'Length, First, Len)
   is
      I    : Big := 0;
      B    : U8;
      Need : Big;
      Low  : U8;
      High : U8;
   begin
      while I < Len loop
         pragma Loop_Invariant (I in 0 .. Len - 1);
         pragma Loop_Variant (Increases => I);
         B := Pool (First + I);
         Low := 16#80#;
         High := 16#bf#;
         case B is
            when 16#00# .. 16#7f# =>
               Need := 0;
            when 16#c2# .. 16#df# =>
               Need := 1;
            when 16#e0# =>
               Need := 2;
               Low := 16#a0#;
            when 16#e1# .. 16#ec# | 16#ee# .. 16#ef# =>
               Need := 2;
            when 16#ed# =>
               Need := 2;
               High := 16#9f#;
            when 16#f0# =>
               Need := 3;
               Low := 16#90#;
            when 16#f1# .. 16#f3# =>
               Need := 3;
            when 16#f4# =>
               Need := 3;
               High := 16#8f#;
            when others =>
               return False;
         end case;
         if Need > Len - I - 1 then
            return False;
         end if;
         if Need > 0 then
            if Pool (First + I + 1) not in Low .. High then
               return False;
            end if;
            for K in 2 .. Need loop
               if not Continuation (Pool (First + I + K)) then
                  return False;
               end if;
            end loop;
         end if;
         I := I + 1 + Need;
      end loop;
      return True;
   end Valid_Utf_8;

   function Bump (T : Tally; By : Tally) return Tally is (if T <= Tally'Last - By then T + By else Tally'Last);

   procedure Add (V : in out Votes; Pool : Byte_Array; S : Span) is
      First   : constant Big := Big (S.First);
      Len     : constant Big := Big (S.Len);
      Reads   : Boolean;
      Telling : Tally;
   begin
      if not Fits (Pool'Length, First, Len) or else not Has_High (Pool, First, Len)
        or else Is_Binary (Pool, First, Len)
      then
         return;
      end if;
      V.Any_High := True;
      if Valid_Utf_8 (Pool, First, Len) then
         V.Utf_8 := Bump (V.Utf_8, 1);
         return;
      end if;
      if not Has_High_Pair (Pool, First, Len) then
         return;
      end if;
      for E in Double_Byte loop
         Reads_As (E, Pool, First, Len, Reads, Telling);
         if Reads then
            V.Texts (E) := Bump (V.Texts (E), 1);
            V.Telling (E) := Bump (V.Telling (E), Telling);
         end if;
      end loop;
   end Add;

   procedure Verdict (V : Votes; E : out Encoding; B : out Basis) is
      Best : Tally := V.Utf_8;
      Top  : array (Double_Byte) of Boolean;
      T    : Tallies renames V.Telling;
   begin
      E := Windows_1252;
      B := Detected;
      if not V.Any_High then
         B := Plain_Ascii;
         return;
      end if;
      for D in Double_Byte loop
         Best := Tally'Max (Best, V.Texts (D));
      end loop;
      if Best = 0 then
         return;
      end if;
      if V.Utf_8 = Best then
         E := Utf_8;
         return;
      end if;
      for D in Double_Byte loop
         Top (D) := V.Texts (D) = Best;
      end loop;
      if Top (Shift_Jis) and then T (Shift_Jis) /= 0 and then T (Shift_Jis) >= T (Gbk) then
         E := Shift_Jis;
      elsif Top (Big5) and then T (Big5) /= 0 then
         E := Big5;
      elsif Top (Gbk) and then T (Gbk) /= 0 then
         E := Gbk;
      elsif Top (Euc_Kr) and then not Top (Shift_Jis) and then not Top (Gbk) and then not Top (Big5) then
         E := Euc_Kr;
      end if;
   end Verdict;

end Lw.Encodings;
