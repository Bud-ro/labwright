with Lw.Octets; use Lw.Octets;

package body Lw.Type_Write is

   procedure Put (Target : in out Byte_Array; S : in out Sink; Value : U8) is
   begin
      if S.Pos >= Pos_Cap then
         S.Ok := False;
         return;
      end if;
      if S.Writing and then S.Pos < Target'Length then
         Target (Target'First + S.Pos) := Value;
      end if;
      S.Pos := S.Pos + 1;
   end Put;

   procedure Put16 (Target : in out Byte_Array; S : in out Sink; Value : U32) is
   begin
      Put (Target, S, Byte_Of (Value, Byte_Bits));
      Put (Target, S, Byte_Of (Value, 0));
   end Put16;

   procedure Put32 (Target : in out Byte_Array; S : in out Sink; Value : U32) is
   begin
      Put (Target, S, Byte_Of (Value, 3 * Byte_Bits));
      Put (Target, S, Byte_Of (Value, 2 * Byte_Bits));
      Put (Target, S, Byte_Of (Value, Byte_Bits));
      Put (Target, S, Byte_Of (Value, 0));
   end Put32;

   procedure Put_Span (Target : in out Byte_Array; S : in out Sink; Pool : Byte_Array; From : Span) is
      Len  : constant Big := Big (From.Len);
      Stop : Big;
      Last : Big;
   begin
      if not Fits (Pool'Length, Big (From.First), Len) then
         S.Ok := False;
         return;
      end if;
      Stop := Big'Min (S.Pos + Len, Pos_Cap);
      Last := Big'Min (Stop, Target'Length);
      if S.Writing and then Last > S.Pos then
         Target (Target'First + S.Pos .. Target'First + Last - 1) :=
           Pool (Big (From.First) .. Big (From.First) + Last - S.Pos - 1);
      end if;
      if S.Pos + Len > Pos_Cap then
         S.Ok := False;
      end if;
      S.Pos := Stop;
   end Put_Span;

   procedure Mark
     (Marks : in out Extent_Array; S : in out Sink; Base : Big; T : Table_Id; Row : Big; Start : Big; Len : Big)
   is
   begin
      if not S.Recording then
         return;
      end if;
      if S.Mark_Count >= Marks'Length or else Row not in 0 .. U32_Last or else Base not in 0 .. U32_Last
        or else Start not in 0 .. Pos_Cap or else Base + Start > U32_Last or else Len not in 0 .. U32_Last
      then
         S.Ok := False;
         return;
      end if;
      Marks (S.Mark_Count) :=
        (Table => Code (T), Field => No_Field, Row => U32 (Row), Start => U32 (Base + Start), Len => U32 (Len));
      S.Mark_Count := S.Mark_Count + 1;
   end Mark;

   procedure Mark_Field
     (Marks : in out Extent_Array; S : in out Sink; Base : Big; T : Table_Id; Field : Natural; Row : Big; Start : Big;
      Len   : Big)
   is
   begin
      if not S.Recording or else Len = 0 then
         return;
      end if;
      if S.Mark_Count >= Marks'Length or else Field >= Natural (No_Field) or else Row not in 0 .. U32_Last
        or else Base not in 0 .. U32_Last or else Start not in 0 .. Pos_Cap or else Base + Start > U32_Last
        or else Len not in 0 .. U32_Last
      then
         S.Ok := False;
         return;
      end if;
      Marks (S.Mark_Count) :=
        (Table => Code (T), Field => U16 (Field), Row => U32 (Row), Start => U32 (Base + Start), Len => U32 (Len));
      S.Mark_Count := S.Mark_Count + 1;
   end Mark_Field;

   procedure Pascal_Row
     (Texts : Text_Array; Row : Big; Pool : Byte_Array; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array;
      S : in out Sink)
   with
     Pre  => Texts'First = 0 and then Pool'First = 0 and then Sound (S, Marks) and then Row in Texts'Range,
     Post => Sound (S, Marks)
   is
      Start : constant Big := S.Pos;
      Text  : constant Span := Texts (Row).Content;
   begin
      Put (Target, S, U8 (Text.Len mod U8_Modulus));
      Put_Span (Target, S, Pool, Text);
      Mark (Marks, S, Base, T_Text, Row, Start, S.Pos - Start);
   end Pascal_Row;

   procedure Counted_Row
     (Texts : Text_Array; Row : Big; Pool : Byte_Array; Base : Big; Target : in out Byte_Array;
      Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Texts'First = 0 and then Pool'First = 0 and then Sound (S, Marks) and then Row in Texts'Range,
     Post => Sound (S, Marks)
   is
      Start : constant Big := S.Pos;
      Text  : constant Span := Texts (Row).Content;
   begin
      Put32 (Target, S, Text.Len);
      Put_Span (Target, S, Pool, Text);
      Mark (Marks, S, Base, T_Text, Row, Start, S.Pos - Start);
   end Counted_Row;

   procedure Word_Row
     (Words : Word_Array; Row : Big; Wide : Boolean; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array;
      S : in out Sink)
   with
     Pre  => Words'First = 0 and then Sound (S, Marks) and then Row in Words'Range,
     Post => Sound (S, Marks)
   is
      Start : constant Big := S.Pos;
   begin
      if Wide then
         Put32 (Target, S, Words (Row).Value);
      else
         Put16 (Target, S, Words (Row).Value);
      end if;
      Mark (Marks, S, Base, T_Word, Row, Start, S.Pos - Start);
   end Word_Row;

   procedure Byte_Row
     (Words : Word_Array; Row : Big; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Words'First = 0 and then Sound (S, Marks) and then Row in Words'Range,
     Post => Sound (S, Marks)
   is
      Start : constant Big := S.Pos;
   begin
      Put (Target, S, U8 (Words (Row).Value mod U8_Modulus));
      Mark (Marks, S, Base, T_Word, Row, Start, S.Pos - Start);
   end Byte_Row;

   procedure Encode_Trailer
     (Words : Word_Array; T : Type_Row; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Words'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks)
   is
      First : constant Big := Big (T.Extra_First);
      Wide  : constant Boolean := T.C = Word32_Len;
   begin
      if T.C = 0 then
         if T.Extra_Count /= 0 then
            S.Ok := False;
         end if;
         return;
      end if;
      if (T.C /= Word32_Len and then T.C /= Index_Len) or else T.Extra_Count < T.Words_Count
        or else First + Big (T.Extra_Count) > Words'Length or else T.Extra_Count - T.Words_Count > U32 (U16'Last)
      then
         S.Ok := False;
         return;
      end if;
      Put16 (Target, S, T.A);
      Put16 (Target, S, T.B);
      for I in First .. First + Big (T.Words_Count) - 1 loop
         pragma Loop_Invariant (Sound (S, Marks));
         Word_Row (Words, I, Wide, Base, Target, Marks, S);
      end loop;
      Put16 (Target, S, T.Extra_Count - T.Words_Count);
      for I in First + Big (T.Words_Count) .. First + Big (T.Extra_Count) - 1 loop
         pragma Loop_Invariant (Sound (S, Marks));
         Byte_Row (Words, I, Base, Target, Marks, S);
      end loop;
   end Encode_Trailer;

   procedure Class_Name
     (Texts : Text_Array; First : Big; Count : Big; Pool : Byte_Array; Base : Big; Target : in out Byte_Array;
      Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Texts'First = 0 and then Pool'First = 0 and then Sound (S, Marks) and then First in 0 .. U32_Last
       and then Count in 1 .. U32_Last
       and then First + Count <= Texts'Length,
     Post => Sound (S, Marks)
   is
      Start : Big;
      Text  : constant Span := Texts (First).Content;
      Total : Big := 1;
   begin
      if Count = 1 and then Fits (Pool'Length, Big (Text.First), Big (Text.Len))
        and then Is_Root_Class (Pool, Big (Text.First), Big (Text.Len))
      then
         Put (Target, S, Root_Class'Length);
         Start := S.Pos;
         Put_Span (Target, S, Pool, Text);
         Mark (Marks, S, Base, T_Text, First, Start, S.Pos - Start);
         return;
      end if;
      for I in First .. First + Count - 1 loop
         pragma Loop_Invariant (Total in 1 .. Max_Pascal);
         Total := Total + 1 + Big (Texts (I).Content.Len);
         if Total > Max_Pascal then
            S.Ok := False;
            return;
         end if;
      end loop;
      Put (Target, S, U8 (Total));
      for I in First .. First + Count - 1 loop
         pragma Loop_Invariant (Sound (S, Marks));
         Pascal_Row (Texts, I, Pool, Base, Target, Marks, S);
      end loop;
      Put (Target, S, Class_Terminator);
   end Class_Name;

   procedure Encode_Dot_Net
     (Words : Word_Array; Texts : Text_Array; T : Type_Row; Pool : Byte_Array; Base : Big; Target : in out Byte_Array;
      Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Words'First = 0 and then Texts'First = 0 and then Pool'First = 0 and then Sound (S, Marks)
       and then Big (T.Texts_First) + Big (T.Texts_Count) <= Texts'Length
       and then Big (T.Extra_First) + Big (T.Extra_Count) <= Words'Length,
     Post => Sound (S, Marks)
   is
   begin
      if T.Extra_Count = 0 and then T.Texts_Count = 0 then
         return;
      end if;
      if T.Extra_Count /= 1 or else T.Texts_Count /= 1 then
         S.Ok := False;
         return;
      end if;
      Word_Row (Words, Big (T.Extra_First), True, Base, Target, Marks, S);
      Counted_Row (Texts, Big (T.Texts_First), Pool, Base, Target, Marks, S);
   end Encode_Dot_Net;

   procedure Encode_Auto_Ref
     (Words : Word_Array; T : Type_Row; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array;
      S : in out Sink)
   with
     Pre  => Words'First = 0 and then Sound (S, Marks)
       and then Big (T.Extra_First) + Big (T.Extra_Count) <= Words'Length,
     Post => Sound (S, Marks)
   is
      First : constant Big := Big (T.Extra_First);
      Count : constant Big := Big (T.Extra_Count);
   begin
      if T.Texts_Count /= 0 then
         S.Ok := False;
         return;
      end if;
      if Count = 0 then
         return;
      end if;
      if Count < Auto_Ref_Bare_Words or else (Count - Auto_Ref_Bare_Words) mod Auto_Ref_Entry_Words /= 0
        or else (Count - Auto_Ref_Bare_Words) / Auto_Ref_Entry_Words > Big (U8'Last)
        or else Words (First).Value > U32 (U8'Last)
      then
         S.Ok := False;
         return;
      end if;
      Byte_Row (Words, First, Base, Target, Marks, S);
      Put (Target, S, U8 ((Count - Auto_Ref_Bare_Words) / Auto_Ref_Entry_Words));
      for K in First + 1 .. First + Count - 1 loop
         pragma Loop_Invariant (Sound (S, Marks));
         Word_Row (Words, K, True, Base, Target, Marks, S);
      end loop;
   end Encode_Auto_Ref;

   procedure Padded_Pascal_Row
     (Texts : Text_Array; Row : Big; Pool : Byte_Array; Base : Big; Target : in out Byte_Array;
      Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Texts'First = 0 and then Pool'First = 0 and then Sound (S, Marks) and then Row in Texts'Range,
     Post => Sound (S, Marks)
   is
   begin
      Pascal_Row (Texts, Row, Pool, Base, Target, Marks, S);
      if Texts (Row).Content.Len mod 2 = 0 then
         Put (Target, S, 0);
      end if;
   end Padded_Pascal_Row;

   procedure Encode_Tag_Refnum
     (Words : Word_Array; Texts : Text_Array; T : Type_Row; Pool : Byte_Array; Base : Big; Target : in out Byte_Array;
      Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Words'First = 0 and then Texts'First = 0 and then Pool'First = 0 and then Sound (S, Marks)
       and then Big (T.Texts_First) + Big (T.Texts_Count) <= Texts'Length
       and then Big (T.Extra_First) + Big (T.Extra_Count) <= Words'Length,
     Post => Sound (S, Marks)
   is
      First   : constant Big := Big (T.Extra_First);
      Count   : constant Big := Big (T.Extra_Count);
      Library : constant Boolean := T.A /= Visa;
   begin
      if Count = 0 and then T.Texts_Count = 0 then
         return;
      end if;
      if Count = 0 or else Count - 1 > Big (U16'Last) or else T.Texts_Count /= (if Library then 2 else 1) then
         S.Ok := False;
         return;
      end if;
      Padded_Pascal_Row (Texts, Big (T.Texts_First), Pool, Base, Target, Marks, S);
      Put16 (Target, S, U32 (Count - 1));
      for K in First .. First + Count - 2 loop
         pragma Loop_Invariant (Sound (S, Marks));
         if Words (K).Value > U32 (U16'Last) then
            S.Ok := False;
            return;
         end if;
         Word_Row (Words, K, False, Base, Target, Marks, S);
      end loop;
      if Library then
         Padded_Pascal_Row (Texts, Big (T.Texts_First) + 1, Pool, Base, Target, Marks, S);
      end if;
      Word_Row (Words, First + Count - 1, True, Base, Target, Marks, S);
   end Encode_Tag_Refnum;

   procedure Encode_Tag_Version
     (Words : Word_Array; T : Type_Row; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array;
      S : in out Sink)
   with
     Pre  => Words'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks)
   is
   begin
      if T.Extra_Count > 1 or else Big (T.Extra_First) + Big (T.Extra_Count) > Words'Length then
         S.Ok := False;
      elsif T.Extra_Count = 1 then
         Word_Row (Words, Big (T.Extra_First), True, Base, Target, Marks, S);
      end if;
   end Encode_Tag_Version;

   procedure Encode_Refnum_Tail
     (Words : Word_Array; Texts : Text_Array; T : Type_Row; Pool : Byte_Array; Base : Big; Target : in out Byte_Array;
      Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Words'First = 0 and then Texts'First = 0 and then Pool'First = 0 and then Sound (S, Marks)
       and then Big (T.Texts_First) + Big (T.Texts_Count) <= Texts'Length,
     Post => Sound (S, Marks)
   is
      First : constant Big := Big (T.Extra_First);
      Count : constant Big := Big (T.Extra_Count);
      I     : Big;
   begin
      if First + Count > Words'Length then
         S.Ok := False;
         return;
      end if;
      if T.A = Refnum_Value (Lv_Object_Control) then
         if Count = 0 then
            if T.Texts_Count /= 0 then
               S.Ok := False;
            end if;
            return;
         end if;
         if Count < Control_Words or else Count > Control_Words + 1
           or else (Words (First + 1).Value = 0) /= (Count = Control_Words)
         then
            S.Ok := False;
            return;
         end if;
         Word_Row (Words, First, False, Base, Target, Marks, S);
         Word_Row (Words, First + 1, False, Base, Target, Marks, S);
         if Count = Control_Words then
            if T.Texts_Count /= 0 then
               S.Ok := False;
            end if;
            return;
         end if;
         Word_Row (Words, First + 2, True, Base, Target, Marks, S);
         Put32 (Target, S, T.Texts_Count);
         for K in Big (T.Texts_First) .. Big (T.Texts_First) + Big (T.Texts_Count) - 1 loop
            pragma Loop_Invariant (Sound (S, Marks));
            Pascal_Row (Texts, K, Pool, Base, Target, Marks, S);
         end loop;
         return;
      elsif T.A = Event_Registration then
         if T.Texts_Count /= 0 then
            S.Ok := False;
            return;
         end if;
         if Count = 0 then
            return;
         end if;
         if (Count - 1) mod Event_Words /= 0 or else (Count - 1) / Event_Words > Big (U16'Last) then
            S.Ok := False;
            return;
         end if;
         Word_Row (Words, First, False, Base, Target, Marks, S);
         Put16 (Target, S, U32 ((Count - 1) / Event_Words));
         I := First + 1;
         while I < First + Count loop
            pragma Loop_Invariant (Sound (S, Marks) and then I in First + 1 .. First + Count - 1
                                   and then (I - First - 1) mod Event_Words = 0);
            pragma Loop_Variant (Increases => I);
            Word_Row (Words, I, False, Base, Target, Marks, S);
            Word_Row (Words, I + 1, True, Base, Target, Marks, S);
            Word_Row (Words, I + 2, False, Base, Target, Marks, S);
            I := I + Event_Words;
         end loop;
         return;
      elsif T.A = Dot_Net then
         Encode_Dot_Net (Words, Texts, T, Pool, Base, Target, Marks, S);
         return;
      elsif T.A = Auto_Ref then
         Encode_Auto_Ref (Words, T, Base, Target, Marks, S);
         return;
      elsif T.A = Visa or else T.A = Ivi or else T.A = User_Defined or else T.A = User_Defined_Tag
        or else T.A = User_Defined_Tag_Flattened
      then
         Encode_Tag_Refnum (Words, Texts, T, Pool, Base, Target, Marks, S);
         return;
      end if;
      if T.Texts_Count /= 0 then
         Class_Name (Texts, Big (T.Texts_First), Big (T.Texts_Count), Pool, Base, Target, Marks, S);
      end if;
      if T.A = Refnum_Value (Class_Instance) or else T.A = Refnum_Value (Data_Value_Reference) then
         if Count > 1 then
            S.Ok := False;
            return;
         end if;
         if Count = 1 then
            Byte_Row (Words, First, Base, Target, Marks, S);
         end if;
      elsif Count /= 0 then
         S.Ok := False;
      end if;
   end Encode_Refnum_Tail;

   procedure Encode_Descriptor
     (Types : Type_Array; Words : Word_Array; Texts : Text_Array; Pool : Byte_Array; Deviations : Deviation_Array;
      Type_Dev : U32_Array; Row : Big; Form : Grammar; Depth, Base : Big; Target : in out Byte_Array;
      Marks : in out Extent_Array; S : in out Sink)
   is
      T          : Type_Row;
      Start      : constant Big := S.Pos;
      Body_At    : Big;
      Shape_Code : U8;
      Label      : Span;
      Dev        : Big;
      Stated     : Span;
      Len        : Big;
   begin
      if Row not in Types'Range or else Row >= Type_Dev'Length then
         S.Ok := False;
         return;
      end if;
      T := Types (Row);
      if Big (T.Words_First) + Big (T.Words_Count) > Words'Length
        or else Big (T.Texts_First) + Big (T.Texts_Count) > Texts'Length
      then
         S.Ok := False;
         return;
      end if;
      Put (Target, S, 0);
      Put (Target, S, 0);
      Put (Target, S, T.Flags or (if T.Has_Label /= 0 then Label_Flag else 0));
      Put (Target, S, T.Code);
      Body_At := S.Pos;
      Shape_Code := T.Shape;
      if Shape_Code > Shape'Pos (Shape'Last) then
         S.Ok := False;
         return;
      end if;
      if (T.C /= 0 and then Shape_Code /= Code (Func))
        or else (T.Extra_Count /= 0 and then Shape_Code /= Code (Func) and then Shape_Code /= Code (Refnum)
                 and then Shape_Code /= Code (Tag))
      then
         S.Ok := False;
         return;
      end if;
      case Shape'Val (Shape_Code) is
         when Empty_Shape | Other =>
            null;
         when Numeric =>
            if Form /= Inline_Grammar then
               Put (Target, S, U8 (T.A mod U8_Modulus));
            end if;
         when Enumeration =>
            Put16 (Target, S, T.Texts_Count);
            for I in Big (T.Texts_First) .. Big (T.Texts_First) + Big (T.Texts_Count) - 1 loop
               pragma Loop_Invariant (Sound (S, Marks));
               Pascal_Row (Texts, I, Pool, Base, Target, Marks, S);
            end loop;
            if (S.Pos - Body_At) mod 2 /= 0 then
               Put (Target, S, 0);
            end if;
            if Form = Pool_Grammar then
               Put (Target, S, U8 (T.A mod U8_Modulus));
            end if;
         when Text_Shape | Poly =>
            Put32 (Target, S, T.A);
         when Tag =>
            Put32 (Target, S, T.B);
            Put16 (Target, S, T.A);
            Encode_Tag_Version (Words, T, Base, Target, Marks, S);
         when Array_Shape =>
            Put16 (Target, S, T.Words_Count);
            for I in Big (T.Words_First) .. Big (T.Words_First) + Big (T.Words_Count) - 1 loop
               pragma Loop_Invariant (Sound (S, Marks));
               Word_Row (Words, I, True, Base, Target, Marks, S);
            end loop;
            Put16 (Target, S, T.A);
         when Cluster | Map_Shape =>
            Put16 (Target, S, T.Words_Count);
            for I in Big (T.Words_First) .. Big (T.Words_First) + Big (T.Words_Count) - 1 loop
               pragma Loop_Invariant (Sound (S, Marks));
               Word_Row (Words, I, False, Base, Target, Marks, S);
            end loop;
         when Func =>
            Put16 (Target, S, T.Words_Count);
            for I in Big (T.Words_First) .. Big (T.Words_First) + Big (T.Words_Count) - 1 loop
               pragma Loop_Invariant (Sound (S, Marks));
               Word_Row (Words, I, False, Base, Target, Marks, S);
            end loop;
            Encode_Trailer (Words, T, Base, Target, Marks, S);
         when Block_Shape =>
            Put32 (Target, S, T.A);
         when Block_Of =>
            Put32 (Target, S, T.B);
            Put16 (Target, S, T.A);
         when Unit_Shape =>
            if T.Words_Count mod 2 /= 0 then
               S.Ok := False;
               return;
            end if;
            Put16 (Target, S, T.Words_Count / 2);
            for I in Big (T.Words_First) .. Big (T.Words_First) + Big (T.Words_Count) - 1 loop
               pragma Loop_Invariant (Sound (S, Marks));
               Word_Row (Words, I, False, Base, Target, Marks, S);
            end loop;
            if Form /= Inline_Grammar then
               Put (Target, S, U8 (T.A mod U8_Modulus));
            end if;
         when Measure | Pointer | Holder =>
            Put16 (Target, S, T.A);
         when Refnum =>
            Put16 (Target, S, T.A);
            if T.B = Clients_Present then
               Put16 (Target, S, T.Words_Count);
               for I in Big (T.Words_First) .. Big (T.Words_First) + Big (T.Words_Count) - 1 loop
                  pragma Loop_Invariant (Sound (S, Marks));
                  Word_Row (Words, I, False, Base, Target, Marks, S);
               end loop;
            end if;
            Encode_Refnum_Tail (Words, Texts, T, Pool, Base, Target, Marks, S);
         when Typedef =>
            Put32 (Target, S, T.A);
            Put32 (Target, S, T.Texts_Count);
            for I in Big (T.Texts_First) .. Big (T.Texts_First) + Big (T.Texts_Count) - 1 loop
               pragma Loop_Invariant (Sound (S, Marks));
               Pascal_Row (Texts, I, Pool, Base, Target, Marks, S);
            end loop;
            if Big (T.B) >= Types'Length or else Depth >= Types'Length then
               S.Ok := False;
               return;
            end if;
            Encode_Descriptor
              (Types, Words, Texts, Pool, Deviations, Type_Dev, Big (T.B), Form, Depth + 1, Base, Target, Marks, S);
      end case;
      Put_Span (Target, S, Pool, T.Rest);
      if T.Has_Label /= 0 then
         Label := T.Label;
         Put (Target, S, U8 (Label.Len mod U8_Modulus));
         Put_Span (Target, S, Pool, Label);
         if (1 + Big (Label.Len)) mod 2 /= 0 then
            Put (Target, S, 0);
         end if;
      end if;
      Dev := Big (Type_Dev (Row));
      if Type_Dev (Row) /= None then
         if Dev >= Deviations'Length then
            S.Ok := False;
            return;
         end if;
         Stated := Deviations (Dev).Content;
         if Stated.Len /= Index_Len or else not Fits (Pool'Length, Big (Stated.First), Index_Len) then
            S.Ok := False;
            return;
         end if;
         if S.Writing and then Start + 1 < Target'Length then
            Target (Target'First + Start) := Pool (Big (Stated.First));
            Target (Target'First + Start + 1) := Pool (Big (Stated.First) + 1);
         end if;
         Mark (Marks, S, Base, T_Deviation, Dev, Start, Index_Len);
      else
         Len := S.Pos - Start;
         if S.Writing and then Start + 1 < Target'Length then
            Target (Target'First + Start) := Byte_Of (U32 (Len mod 2 ** 32), Byte_Bits);
            Target (Target'First + Start + 1) := Byte_Of (U32 (Len mod 2 ** 32), 0);
         end if;
      end if;
      Mark (Marks, S, Base, T_Type, Row, Start, S.Pos - Start);
   end Encode_Descriptor;

   procedure Encode_Run
     (Types : Type_Array; Words : Word_Array; Texts : Text_Array; Pool : Byte_Array; Deviations : Deviation_Array;
      Type_Dev : U32_Array; First, Count : Big; Form : Grammar; Base : Big; Target : in out Byte_Array;
      Marks : in out Extent_Array; S : in out Sink)
   is
   begin
      if First not in 0 .. U32_Last or else Count not in 0 .. U32_Last or else First + Count > Types'Length then
         S.Ok := False;
         return;
      end if;
      for R in First .. First + Count - 1 loop
         pragma Loop_Invariant (Sound (S, Marks));
         Encode_Descriptor (Types, Words, Texts, Pool, Deviations, Type_Dev, R, Form, 0, Base, Target, Marks, S);
      end loop;
   end Encode_Run;

   procedure Encode_Words16
     (Words : Word_Array; First, Count, Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array;
      S : in out Sink)
   is
   begin
      if First not in 0 .. U32_Last or else Count not in 0 .. U32_Last or else First + Count > Words'Length then
         S.Ok := False;
         return;
      end if;
      Put16 (Target, S, U32 (Count));
      for I in First .. First + Count - 1 loop
         pragma Loop_Invariant (Sound (S, Marks));
         Word_Row (Words, I, False, Base, Target, Marks, S);
      end loop;
   end Encode_Words16;

   procedure Encode_Pool
     (Types : Type_Array; Words : Word_Array; Texts : Text_Array; Pool : Byte_Array; Deviations : Deviation_Array;
      Type_Dev : U32_Array; Head : Type_Pool_Row; Base : Big; Target : in out Byte_Array; Marks : in out Extent_Array;
      S : in out Sink)
   is
   begin
      if Head.Grammar > Grammar'Pos (Inline_Grammar) then
         S.Ok := False;
         return;
      end if;
      Put32 (Target, S, Head.Types_Count);
      Encode_Run
        (Types, Words, Texts, Pool, Deviations, Type_Dev, Big (Head.Types_First), Big (Head.Types_Count),
         Grammar'Val (Head.Grammar), Base, Target, Marks, S);
      Encode_Words16 (Words, Big (Head.Top_First), Big (Head.Top_Count), Base, Target, Marks, S);
   end Encode_Pool;

end Lw.Type_Write;
