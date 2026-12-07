with Lw.Octets; use Lw.Octets;

package body Lw.Maps is

   Value_Mask : constant := 16#7fff_ffff#;

   procedure Canonical (Data : Byte_Array; At_Offset : Big; Value : out U32; After : out Big; Found : out Boolean) with
     Pre => Data'First = 0,
     Post => (if Found then After in At_Offset + Short_Len .. Data'Length and then Value <= Value_Mask)
   is
      High : U16;
   begin
      Value := 0;
      After := At_Offset;
      Found := False;
      if At_Offset < 0 or else At_Offset + Short_Len > Data'Length then
         return;
      end if;
      High := Be16 (Data, At_Offset);
      if High < Long_Flag then
         Value := U32 (High);
         After := At_Offset + Short_Len;
         Found := True;
         return;
      end if;
      if At_Offset + Long_Len > Data'Length then
         return;
      end if;
      Value := Be32 (Data, At_Offset) and Value_Mask;
      if Value < Long_Flag then
         return;
      end if;
      After := At_Offset + Long_Len;
      Found := True;
   end Canonical;

   function Is_Inline (Data : Byte_Array) return Boolean is
     (Data'First = 0 and then Data'Length >= Inline_Descriptors_At and then Be16 (Data, 0) = 0);

   procedure Add_Entry
     (Entries : in out Entry_Array; Entry_Count : in out Length; Item : Type_Map_Entry_Row; State : in out Status)
   with
     Pre  => Entries'First = 0 and then Entry_Count <= Entries'Length,
     Post => Entry_Count <= Entries'Length and then Entry_Count >= Entry_Count'Old
   is
   begin
      if State /= Ok then
         return;
      end if;
      if Entry_Count >= Entries'Length then
         State := No_Room;
         return;
      end if;
      Entries (Entry_Count) := Item;
      Entry_Count := Entry_Count + 1;
   end Add_Entry;

   procedure Decode_Map
     (Data        : Byte_Array;
      Base        : Big;
      Section     : U32;
      File_Pool   : U32;
      Pool_Index  : U32;
      Types       : in out Type_Array;
      Words       : in out Word_Array;
      Texts       : in out Text_Array;
      Deviations  : in out Deviation_Array;
      Pend_Row    : in out U32_Array;
      Pend_At     : in out U32_Array;
      Pend_End    : in out U32_Array;
      Counts      : in out Tables;
      Entries     : in out Entry_Array;
      Entry_Count : in out Length;
      Map         : out Type_Map_Row;
      Has_Pool    : out Boolean;
      Pool        : out Type_Pool_Row;
      Fault       : out Boolean;
      State       : in out Status)
   is
      Entries_First : constant Big := Entry_Count;
      Types_First   : constant Big := Counts.Type_Count;
      Count         : U32;
      Shift         : U32;
      Flags         : U32;
      Kind          : U32;
      At_Word       : Big;
      Found         : Boolean;
      N             : Big;
      Finish        : Big;
      Run           : Fault_State;
   begin
      Map := (Section => Section, Form => Code (Indexed), Pool => File_Pool, First => 0,
              Entries_First => U32 (Entries_First), Entries_Count => 0);
      Pool := (Section => Section, Types_First => 0, Types_Count => 0, Nested_Count => 0, Top_First => 0,
               Top_Count => 0, Grammar => Code (Inline_Grammar));
      Has_Pool := False;
      Fault := True;
      if not Is_Inline (Data) then
         Canonical (Data, 0, Count, At_Word, Found);
         if not Found or else Big (Count) > Data'Length / Short_Len then
            return;
         end if;
         Canonical (Data, At_Word, Shift, At_Word, Found);
         if not Found then
            return;
         end if;
         Map.First := Shift;
         for I in 0 .. Big (Count) - 1 loop
            pragma Loop_Invariant (Entry_Count in Entries_First .. Entries'Length and then At_Word in 0 .. Data'Length);
            Canonical (Data, At_Word, Flags, At_Word, Found);
            if not Found then
               return;
            end if;
            Add_Entry (Entries, Entry_Count, (Type_Index => Shift + U32 (I), Flags => Flags), State);
         end loop;
         if At_Word /= Data'Length then
            return;
         end if;
      else
         N := Big (Be16 (Data, Inline_Count_At));
         Decode_Run
           (Data, Base, Properties_Of (Inline_Grammar), Inline_Descriptors_At, N, Types, Words, Texts, Deviations, Pend_Row, Pend_At,
            Pend_End, Counts, Finish, Run, State);
         if Run.Failed or else State /= Ok then
            Fault := True;
            return;
         end if;
         Decode_Bases
           (Data, Base, Properties_Of (Inline_Grammar), Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Counts, Run,
            State);
         if Run.Failed or else State /= Ok or else Counts.Type_Count < Types_First + N then
            Fault := True;
            return;
         end if;
         Fault := True;
         Pool :=
           (Section      => Section,
            Types_First  => U32 (Types_First),
            Types_Count  => U32 (N),
            Nested_Count => U32 (Counts.Type_Count - Types_First - N),
            Top_First    => U32 (Counts.Word_Count),
            Top_Count    => 0,
            Grammar      => Code (Inline_Grammar));
         Has_Pool := True;
         Map.Form := Code (Inline_Map);
         Map.Pool := Pool_Index;
         Canonical (Data, Finish, Count, At_Word, Found);
         if not Found or else Big (Count) > Data'Length / Short_Len then
            return;
         end if;
         for I in 0 .. Big (Count) - 1 loop
            pragma Loop_Invariant (Entry_Count in Entries_First .. Entries'Length and then At_Word in 0 .. Data'Length);
            Canonical (Data, At_Word, Kind, At_Word, Found);
            if not Found then
               return;
            end if;
            Canonical (Data, At_Word, Flags, At_Word, Found);
            if not Found then
               return;
            end if;
            Add_Entry (Entries, Entry_Count, (Type_Index => Kind, Flags => Flags), State);
         end loop;
         if At_Word /= Data'Length then
            return;
         end if;
      end if;
      if State /= Ok then
         return;
      end if;
      Map.Entries_Count := U32 (Entry_Count - Entries_First);
      Fault := False;
   end Decode_Map;

   procedure Decode_Heap_Types
     (Data       : Byte_Array;
      Base       : Big;
      Section    : U32;
      Pool_Index : U32;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Counts     : in out Tables;
      Head       : out Heap_Types_Row;
      Has_Pool   : out Boolean;
      Pool       : out Type_Pool_Row;
      Fault      : out Boolean;
      State      : in out Status)
   is
      Types_First : constant Big := Counts.Type_Count;
      N           : Big;
      Finish      : Big;
      Run         : Fault_State;
      Top_First   : Big;
      Top_Count   : Big;
      Top_End     : Big;
   begin
      Head := (Section => Section, Form => Code (Other_Types), A => 0, B => 0, Pool => None,
               Words_First => U32 (Counts.Word_Count), Words_Count => 0, Rest => Empty);
      Pool := (Section => Section, Types_First => 0, Types_Count => 0, Nested_Count => 0, Top_First => 0,
               Top_Count => 0, Grammar => Code (Inline_Grammar));
      Has_Pool := False;
      Fault := False;
      if Data'Length = Word_Len then
         Head.Form := Code (One_Word);
         Head.A := U32 (Be16 (Data, 0));
      elsif Data'Length = Compact_Len then
         Head.Form := Code (Compact);
         Head.A := U32 (Be16 (Data, 0));
         Head.B := U32 (Be16 (Data, Compact_First_At));
      elsif Is_Inline (Data) and then Frames_Pool (Data) then
         N := Big (Be32 (Data, 0));
         Decode_Run
           (Data, Base, Properties_Of (Inline_Grammar), Pool_Count_Len, N, Types, Words, Texts, Deviations, Pend_Row, Pend_At,
            Pend_End, Counts, Finish, Run, State);
         if Run.Failed or else State /= Ok then
            Fault := True;
            return;
         end if;
         Decode_Top (Data, Finish, Words, Counts, Top_First, Top_Count, Top_End, Fault, State);
         if Fault or else State /= Ok or else Top_End /= Data'Length then
            Fault := True;
            return;
         end if;
         Decode_Bases
           (Data, Base, Properties_Of (Inline_Grammar), Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Counts, Run,
            State);
         if Run.Failed or else State /= Ok or else Counts.Type_Count < Types_First + N then
            Fault := True;
            return;
         end if;
         Pool :=
           (Section      => Section,
            Types_First  => U32 (Types_First),
            Types_Count  => U32 (N),
            Nested_Count => U32 (Counts.Type_Count - Types_First - N),
            Top_First    => U32 (Top_First),
            Top_Count    => 0,
            Grammar      => Code (Inline_Grammar));
         Has_Pool := True;
         Head.Form := Code (Inline_Types);
         Head.Pool := Pool_Index;
         Head.Words_First := U32 (Top_First);
         Head.Words_Count := U32 (Top_Count);
      else
         Head.Rest := (First => U32 (Base), Len => U32 (Data'Length));
      end if;
   end Decode_Heap_Types;

   procedure Put_Packed (Target : in out Byte_Array; S : in out Sink; Value : U32) with
     Pre  => S.Pos in 0 .. Pos_Cap,
     Post => S.Pos in 0 .. Pos_Cap and then S.Mark_Count = S'Old.Mark_Count
   is
   begin
      if Value < Long_Flag then
         Put16 (Target, S, Value);
      else
         Put32 (Target, S, Value or Long_Bit);
      end if;
   end Put_Packed;

   procedure Encode_Map
     (Types      : Type_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Entries    : Entry_Array;
      Map        : Type_Map_Row;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   is
      First : constant Big := Big (Map.Entries_First);
      Start : Big;
      Head  : Type_Pool_Row;
   begin
      if First + Big (Map.Entries_Count) > Entries'Length then
         S.Ok := False;
         return;
      end if;
      if Map.Form = Code (Indexed) then
         Put_Packed (Target, S, Map.Entries_Count);
         Put_Packed (Target, S, Map.First);
         for I in First .. First + Big (Map.Entries_Count) - 1 loop
            pragma Loop_Invariant (Sound (S, Marks));
            Start := S.Pos;
            Put_Packed (Target, S, Entries (I).Flags);
            Mark (Marks, S, Base, T_Type_Map_Entry, I, Start, S.Pos - Start);
         end loop;
      elsif Map.Form = Code (Inline_Map) then
         if Big (Map.Pool) >= Pools'Length then
            S.Ok := False;
            return;
         end if;
         Head := Pools (Big (Map.Pool));
         Start := S.Pos;
         Put16 (Target, S, 0);
         Put16 (Target, S, Head.Types_Count);
         Encode_Run
           (Types, Words, Texts, Pool, Deviations, Type_Dev, Big (Head.Types_First), Big (Head.Types_Count),
            Inline_Grammar, Base, Target, Marks, S);
         Mark (Marks, S, Base, T_Type_Pool, Big (Map.Pool), Start, S.Pos - Start);
         Put_Packed (Target, S, Map.Entries_Count);
         for I in First .. First + Big (Map.Entries_Count) - 1 loop
            pragma Loop_Invariant (Sound (S, Marks));
            Start := S.Pos;
            Put_Packed (Target, S, Entries (I).Type_Index);
            Put_Packed (Target, S, Entries (I).Flags);
            Mark (Marks, S, Base, T_Type_Map_Entry, I, Start, S.Pos - Start);
         end loop;
      else
         S.Ok := False;
      end if;
   end Encode_Map;

   procedure Encode_Heap_Types
     (Types      : Type_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Head       : Heap_Types_Row;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   is
      Start : Big;
      Owned : Type_Pool_Row;
   begin
      if Head.Form = Code (One_Word) then
         Put16 (Target, S, Head.A);
      elsif Head.Form = Code (Compact) then
         Put16 (Target, S, Head.A);
         Put16 (Target, S, Head.B);
      elsif Head.Form = Code (Inline_Types) then
         if Big (Head.Pool) >= Pools'Length then
            S.Ok := False;
            return;
         end if;
         Owned := Pools (Big (Head.Pool));
         Start := S.Pos;
         Put32 (Target, S, Owned.Types_Count);
         Encode_Run
           (Types, Words, Texts, Pool, Deviations, Type_Dev, Big (Owned.Types_First), Big (Owned.Types_Count),
            Inline_Grammar, Base, Target, Marks, S);
         Mark (Marks, S, Base, T_Type_Pool, Big (Head.Pool), Start, S.Pos - Start);
         Encode_Words16 (Words, Big (Head.Words_First), Big (Head.Words_Count), Base, Target, Marks, S);
      elsif Head.Form /= Code (Other_Types) then
         S.Ok := False;
         return;
      end if;
      Put_Span (Target, S, Pool, Head.Rest);
   end Encode_Heap_Types;

end Lw.Maps;
