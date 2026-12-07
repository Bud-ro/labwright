with Lw.Row_Places; use Lw.Row_Places;
package body Lw.Declared_Write is

   procedure Put_Int (Target : in out Byte_Array; S : in out Sink; C : Coding; Value : U32) is
      N : constant Big := Width (C);
   begin
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Loop_Entry.Mark_Count
                                and then S.Recording = S'Loop_Entry.Recording
                                and then S.Writing = S'Loop_Entry.Writing);
         Put (Target, S, U8 ((Value / 2 ** Natural (8 * (if Little (C) then K else N - 1 - K))) mod U8_Modulus));
      end loop;
   end Put_Int;

   procedure Put_Zeros (Target : in out Byte_Array; S : in out Sink; N : Big) is
   begin
      if N < 0 or else N > Pos_Cap then
         S.Ok := False;
         return;
      end if;
      for K in 1 .. N loop
         pragma Loop_Invariant (S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Loop_Entry.Mark_Count
                                and then S.Recording = S'Loop_Entry.Recording
                                and then S.Writing = S'Loop_Entry.Writing);
         exit when not S.Ok;
         Put (Target, S, 0);
      end loop;
   end Put_Zeros;

   function Row_Image_Of
     (Child : Table_Id; Row : Big; Words : Word_Array; Texts : Text_Array; Store : Byte_Array; Where : Region_Map)
      return Row_Image
   is
      Image : Row_Image := Blank;
   begin
      case Child is
         when T_Word =>
            if Row in Words'Range then
               Set (Image, Word_At (0), Words (Row).Value);
            end if;
         when T_Text =>
            if Row in Texts'Range then
               Set_Span (Image, 0, Texts (Row).Content);
            end if;
         when Stored =>
            if Row in 0 .. Cap (Where, Child) - 1 then
               Image := Load (Store, Where, Child, Row);
            end if;
         when others =>
            null;
      end case;
      return Image;
   end Row_Image_Of;

   procedure Write_Field
     (Fd     : Field;
      Ps     : Place_Desc;
      Image  : Row_Image;
      Pool   : Byte_Array;
      Target : in out Byte_Array;
      S      : in out Sink;
      Tail   : in out Big)
   with
     Pre  => Pool'First = 0 and then S.Pos in 0 .. Pos_Cap and then Tail >= -1,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count and then S.Recording = S'Old.Recording
       and then S.Writing = S'Old.Writing and then Tail >= -1
   is
      P : Place := (0, 0);
      V : Span;
   begin
      if Fd.K in Int | Fixed_Bytes | Optional_Bytes | Rest | Pascal | Counted | Slack | Again then
         if Fd.Slot >= Ps.Count then
            S.Ok := False;
            return;
         end if;
         P := Ps.Items (Fd.Slot);
      end if;
      case Fd.K is
         when Int | Again | Slack =>
            if not Readable (P) then
               S.Ok := False;
            elsif Fd.K = Slack then
               Put_Zeros (Target, S, Big (Get (Image, P)));
            else
               Put_Int (Target, S, Fd.C, Get (Image, P));
            end if;
         when Fixed_Bytes | Optional_Bytes | Rest | Pascal | Counted =>
            if P.Size /= Span_Size or else not Fits (Max_Row, P.Offset, Span_Size) then
               S.Ok := False;
               return;
            end if;
            V := Get_Span (Image, P.Offset);
            if Fd.K = Pascal then
               if V.Len > U32 (U8'Last) then
                  S.Ok := False;
                  return;
               end if;
               Put (Target, S, U8 (V.Len));
            elsif Fd.K = Optional_Bytes and then V.Len /= 0 and then Big (V.Len) /= Fd.Len then
               S.Ok := False;
               return;
            elsif Fd.K = Counted then
               Put_Int (Target, S, Be32, V.Len);
            end if;
            Put_Span (Target, S, Pool, V);
         when Magic =>
            Put_Int (Target, S, Be32, Fd.Magic);
         when Zeros =>
            Put_Zeros (Target, S, Fd.Len);
         when Tail_Length =>
            Tail := S.Pos;
            Put_Int (Target, S, Fd.C, 0);
         when Group =>
            S.Ok := False;
      end case;
   end Write_Field;

   procedure Patch_Tail (Target : in out Byte_Array; S : Sink; Tail : Big; C : Coding) with
     Pre => S.Pos in 0 .. Pos_Cap and then Tail >= -1
   is
      N     : constant Big := Width (C);
      Value : U32;
   begin
      if Tail < 0 or else not S.Writing or else S.Pos > Target'Length or else Tail + N > S.Pos then
         return;
      end if;
      Value := U32 ((S.Pos - Tail - N) mod (U32_Last + 1));
      for K in 0 .. N - 1 loop
         Target (Target'First + Tail + K) := U8 ((Value / 2 ** Natural (8 * (if Little (C) then K else N - 1 - K))) mod U8_Modulus);
      end loop;
   end Patch_Tail;

   procedure Mark_Slot
     (Marks : in out Extent_Array; S : in out Sink; Base : Big; T : Table_Id; Slot : Natural; Row : Big; Start : Big)
   is
   begin
      if Marks_Fields (T) and then Start in 0 .. S.Pos then
         Mark_Field (Marks, S, Base, T, Slot, Row, Start, S.Pos - Start);
      end if;
   end Mark_Slot;

   procedure Write_Flat
     (L      : Layout;
      T      : Table_Id;
      Row    : Big;
      Image  : Row_Image;
      Pool   : Byte_Array;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   with
     Pre  => Pool'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Recording = S'Old.Recording and then S.Writing = S'Old.Writing
   is
      List  : constant Description := Fields (L);
      Ps    : constant Place_Desc := Places (T);
      Tail  : Big := -1;
      Start : Big;
   begin
      for I in 1 .. List.Count loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Recording = S'Loop_Entry.Recording
                                and then S.Writing = S'Loop_Entry.Writing and then Tail >= -1);
         exit when not S.Ok;
         Start := S.Pos;
         Write_Field (List.Items (I), Ps, Image, Pool, Target, S, Tail);
         if Marks_Field (List.Items (I)) then
            Mark_Slot (Marks, S, Base, T, List.Items (I).Slot, Row, Start);
         end if;
      end loop;
   end Write_Flat;

   procedure Element
     (L      : Layout;
      Child  : Table_Id;
      Row    : Big;
      Pool   : Byte_Array;
      Words  : Word_Array;
      Texts  : Text_Array;
      Store  : Byte_Array;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   is
      Start : constant Big := S.Pos;
   begin
      if not Has_Row (Child, Row, Words, Texts, Where) then
         S.Ok := False;
         return;
      end if;
      Write_Flat (L, Child, Row, Row_Image_Of (Child, Row, Words, Texts, Store, Where), Pool, Base, Target, Marks, S);
      Mark (Marks, S, Base, Child, Row, Start, S.Pos - Start);
   end Element;

   procedure Write_Group
     (Fd     : Field;
      Ps     : Place_Desc;
      Image  : Row_Image;
      Pool   : Byte_Array;
      Words  : Word_Array;
      Texts  : Text_Array;
      Store  : Byte_Array;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
   is
      First : Length;
      N     : Length;
      Start : Big;
      Each  : constant Layout := Of_Element (Fd.Of_Each);
   begin
      if Fd.Slot >= Ps.Count or else not Fits (Max_Row, Ps.Items (Fd.Slot).Offset, Span_Size) then
         S.Ok := False;
         return;
      end if;
      First := Big (Get (Image, Word_At (Ps.Items (Fd.Slot).Offset)));
      N := Big (Get (Image, Word_At (Ps.Items (Fd.Slot).Offset + Word_Size)));
      if not Has_Row (Fd.Child, First + N - 1, Words, Texts, Where) and then N /= 0 then
         S.Ok := False;
         return;
      end if;
      if Fd.Count = Prefix then
         if Fd.Per not in 1 .. Pair or else N mod Fd.Per /= 0 then
            S.Ok := False;
            return;
         end if;
         Put_Int (Target, S, Fd.C, U32 (N / Fd.Per));
      end if;
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = S'Loop_Entry.Writing
                                and then S.Recording = S'Loop_Entry.Recording);
         exit when not S.Ok;
         Start := S.Pos;
         Element (Each, Fd.Child, First + K, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         if Fd.Stride /= 0 then
            if Start + Fd.Stride < S.Pos then
               S.Ok := False;
            else
               Put_Zeros (Target, S, Start + Fd.Stride - S.Pos);
            end if;
         end if;
      end loop;
   end Write_Group;

   procedure Write_Fields
     (L      : Layout;
      T      : Table_Id;
      Row    : Big;
      Image  : Row_Image;
      Pool   : Byte_Array;
      Words  : Word_Array;
      Texts  : Text_Array;
      Store  : Byte_Array;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink;
      Tail   : out Big;
      Coded  : out Coding)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording
       and then Tail >= -1
   is
      List        : constant Description := Fields (L);
      Ps          : constant Place_Desc := Places (T);
      Writing_0   : constant Boolean := S.Writing;
      Recording_0 : constant Boolean := S.Recording;
      Start       : Big;
   begin
      Tail := -1;
      Coded := Be32;
      for I in 1 .. List.Count loop
         pragma Loop_Invariant (Sound (S, Marks) and then S.Writing = Writing_0 and then S.Recording = Recording_0
                                and then Tail >= -1);
         exit when not S.Ok;
         if List.Items (I).K = Group then
            Write_Group (List.Items (I), Ps, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S);
         else
            if List.Items (I).K = Tail_Length then
               Coded := List.Items (I).C;
            end if;
            Start := S.Pos;
            Write_Field (List.Items (I), Ps, Image, Pool, Target, S, Tail);
            if Marks_Field (List.Items (I)) then
               Mark_Slot (Marks, S, Base, T, List.Items (I).Slot, Row, Start);
            end if;
         end if;
      end loop;
   end Write_Fields;

   procedure Write
     (L      : Layout;
      T      : Table_Id;
      Row    : Big;
      Image  : Row_Image;
      Pool   : Byte_Array;
      Words  : Word_Array;
      Texts  : Text_Array;
      Store  : Byte_Array;
      Where  : Region_Map;
      Base   : Big;
      Target : in out Byte_Array;
      Marks  : in out Extent_Array;
      S      : in out Sink)
   is
      Tail  : Big;
      Coded : Coding;
   begin
      Write_Fields (L, T, Row, Image, Pool, Words, Texts, Store, Where, Base, Target, Marks, S, Tail, Coded);
      if S.Ok then
         Patch_Tail (Target, S, Tail, Coded);
      end if;
   end Write;

end Lw.Declared_Write;
