with Lw.Rules; use Lw.Rules;

package body Lw.Typed is

   type Kind is (Pool_Kind, Map_Kind, Heap_Types_Kind);

   procedure Encode_Section
     (S_Row      : Section_Row;
      Types      : Type_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entries    : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   is
      Head  : constant Big := Big (S_Row.Head);
      Start : constant Big := S.Pos;
   begin
      if S_Row.Body_Table = Code (T_Type_Pool) and then Head < Pools'Length then
         Encode_Pool (Types, Words, Texts, Pool, Deviations, Type_Dev, Pools (Head), Base, Target, Marks, S);
         Mark (Marks, S, Base, T_Type_Pool, Head, Start, S.Pos - Start);
      elsif S_Row.Body_Table = Code (T_Type_Map) and then Head < Maps'Length then
         Encode_Map (Types, Words, Texts, Pool, Deviations, Type_Dev, Pools, Entries, Maps (Head), Base, Target, Marks, S);
         Mark (Marks, S, Base, T_Type_Map, Head, Start, S.Pos - Start);
      elsif S_Row.Body_Table = Code (T_Heap_Types) and then Head < Heap_Types'Length then
         Encode_Heap_Types
           (Types, Words, Texts, Pool, Deviations, Type_Dev, Pools, Heap_Types (Head), Base, Target, Marks, S);
         Mark (Marks, S, Base, T_Heap_Types, Head, Start, S.Pos - Start);
      else
         S.Ok := False;
      end if;
   end Encode_Section;

   procedure Add_Fault
     (Faults : in out Fault_Array; Typed : in out Typed_Counts; Section : Big; At_Offset : Big;
      Reason : Fault_Reason; State : in out Status)
   with
     Pre  => Faults'First = 0 and then Typed.Faults <= Faults'Length,
     Post => Typed.Faults <= Faults'Length and then Typed.Pools = Typed'Old.Pools and then Typed.Maps = Typed'Old.Maps
       and then Typed.Entries = Typed'Old.Entries and then Typed.Heap_Types = Typed'Old.Heap_Types
       and then Typed.Opaques = Typed'Old.Opaques
   is
   begin
      if Typed.Faults >= Faults'Length or else Section not in 0 .. U32_Last or else At_Offset not in 0 .. U32_Last then
         State := No_Room;
         return;
      end if;
      Faults (Typed.Faults) := (Section => U32 (Section), Offset => U32 (At_Offset), Reason => Code (Reason));
      Typed.Faults := Typed.Faults + 1;
   end Add_Fault;

   procedure Index_New_Types
     (Deviations : Deviation_Array; Type_Dev : in out U32_Array; Mark : Tables; Counts : Tables; Ok : out Boolean)
   with
     Pre => Deviations'First = 0 and then Type_Dev'First = 0 and then Mark.Type_Count <= Counts.Type_Count
       and then Mark.Deviation_Count <= Counts.Deviation_Count
       and then Counts.Deviation_Count <= Deviations'Length
   is
      Row : Big;
   begin
      Ok := Counts.Type_Count <= Type_Dev'Length;
      if not Ok then
         return;
      end if;
      for R in Mark.Type_Count .. Counts.Type_Count - 1 loop
         Type_Dev (R) := None;
      end loop;
      for D in Mark.Deviation_Count .. Counts.Deviation_Count - 1 loop
         Row := Big (Deviations (D).Row);
         if Deviations (D).Rule = Code (Type_Length) and then Row < Counts.Type_Count
           and then Row >= Mark.Type_Count
         then
            Type_Dev (Row) := U32 (D);
         end if;
      end loop;
   end Index_New_Types;

   function Fits_Typed
     (Typed      : Typed_Counts;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entries    : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Faults     : Fault_Array;
      Opaques    : Opaque_Array)
      return Boolean
   is
     (Pools'First = 0 and then Maps'First = 0 and then Entries'First = 0 and then Heap_Types'First = 0
       and then Faults'First = 0 and then Opaques'First = 0 and then Typed.Pools <= Pools'Length
       and then Typed.Maps <= Maps'Length and then Typed.Entries <= Entries'Length
      and then Typed.Heap_Types <= Heap_Types'Length and then Typed.Faults <= Faults'Length
      and then Typed.Opaques <= Opaques'Length);

   function Fits_Counts
     (Counts     : Tables;
      Types      : Type_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Deviations : Deviation_Array;
      Pend_Row   : U32_Array;
      Pend_At    : U32_Array;
      Pend_End   : U32_Array)
      return Boolean
   is
     (Types'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Deviations'First = 0
       and then Pend_Row'First = 0 and then Pend_At'First = 0 and then Pend_End'First = 0
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
      and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
      and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
      and then Pend_End'Length = Pend_Row'Length);

   function Reason_Of (Which : Kind) return Fault_Reason is
     (case Which is
         when Pool_Kind       => Types_Undecoded,
         when Map_Kind        => Type_Map_Undecoded,
         when Heap_Types_Kind => Heap_Types_Undecoded);

   function Tag_Of (Which : Kind) return U32 is
     (case Which is
         when Pool_Kind       => Tag_Vctp,
         when Map_Kind        => Tag_Tm80,
         when Heap_Types_Kind => Tag_Dthp);

   procedure Copy_Content (Pool : Byte_Array; Base : Big; Len : Big; Scratch : in out Byte_Array) with
     Pre => Pool'First = 0 and then Scratch'First = 0 and then Fits (Pool'Length, Base, Len)
       and then Len <= Scratch'Length
   is
   begin
      for I in 0 .. Len - 1 loop
         Scratch (I) := Pool (Base + I);
      end loop;
   end Copy_Content;

   procedure Decode_Opaque
     (Which      : Kind;
      Data       : Byte_Array;
      Base       : Big;
      Section    : U32;
      File_Pool  : U32;
      Pool_Count : U32;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Counts     : in out Tables;
      Entries    : in out Entry_Array;
      Entry_Ct   : in out Length;
      New_Pool   : out Type_Pool_Row;
      New_Map    : in out Type_Map_Row;
      New_Heap   : in out Heap_Types_Row;
      Has_Pool   : out Boolean;
      Fault      : out Boolean;
      State      : in out Status)
   with
     Pre  => Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Entries'First = 0 and then Base in 0 .. U32_Last
       and then Data'Length <= U32_Last - Base
       and then Fits_Counts (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Entry_Ct <= Entries'Length,
     Post => Fits_Counts (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Entry_Ct <= Entries'Length
       and then Type_Rows_Added (Deviations'Old, Deviations, Counts'Old.Deviation_Count, Counts.Deviation_Count)
   is
   begin
      case Which is
         when Pool_Kind =>
            Decode_Pool
              (Data, Base, Section, Pool_Grammar, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Counts,
               New_Pool, Fault, State);
            Has_Pool := True;
         when Map_Kind =>
            Decode_Map
              (Data, Base, Section, File_Pool, Pool_Count, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End,
               Counts, Entries, Entry_Ct, New_Map, Has_Pool, New_Pool, Fault, State);
         when Heap_Types_Kind =>
            Decode_Heap_Types
              (Data, Base, Section, Pool_Count, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Counts,
               New_Heap, Has_Pool, New_Pool, Fault, State);
      end case;
   end Decode_Opaque;

   procedure Reencode
     (Which      : Kind;
      Types      : Type_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Entries    : Entry_Array;
      New_Pool   : Type_Pool_Row;
      New_Map    : Type_Map_Row;
      New_Heap   : Heap_Types_Row;
      Echo       : in out Byte_Array;
      S          : out Sink)
   with
     Pre => Types'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Pool'First = 0
       and then Deviations'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Entries'First = 0
   is
      Dummy : Extent_Array (0 .. 0) := [others => (Table => 0, Field => No_Field, Row => 0, Start => 0, Len => 0)];
   begin
      S := (Pos => 0, Ok => True, Writing => True, Recording => False, Mark_Count => 0);
      case Which is
         when Pool_Kind =>
            Encode_Pool (Types, Words, Texts, Pool, Deviations, Type_Dev, New_Pool, 0, Echo, Dummy, S);
         when Map_Kind =>
            Encode_Map (Types, Words, Texts, Pool, Deviations, Type_Dev, Pools, Entries, New_Map, 0, Echo, Dummy, S);
         when Heap_Types_Kind =>
            Encode_Heap_Types (Types, Words, Texts, Pool, Deviations, Type_Dev, Pools, New_Heap, 0, Echo, Dummy, S);
      end case;
   end Reencode;

   function Same_Prefix (Echo : Byte_Array; Scratch : Byte_Array; Len : Big; Pos : Big) return Big with
     Pre  => Echo'First = 0 and then Scratch'First = 0 and then Len in 0 .. Echo'Length and then Len <= Scratch'Length,
     Post => Same_Prefix'Result in 0 .. Len
   is
      Diff : Big := 0;
   begin
      while Diff < Len and then Diff < Pos and then Echo (Diff) = Scratch (Diff) loop
         pragma Loop_Invariant (Diff in 0 .. Len - 1);
         pragma Loop_Variant (Increases => Diff);
         Diff := Diff + 1;
      end loop;
      return Diff;
   end Same_Prefix;

   procedure Convert
     (Sections   : in out Section_Array;
      Opaques    : in out Opaque_Array;
      Pool       : Byte_Array;
      Scratch    : in out Byte_Array;
      Echo       : in out Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Maps       : in out Map_Array;
      Entries    : in out Entry_Array;
      Heap_Types : in out Heap_Types_Array;
      Faults     : in out Fault_Array;
      Dropped    : in out Byte_Array;
      Renumber   : in out U32_Array;
      Counts     : in out Tables;
      Typed      : in out Typed_Counts;
      State      : in out Status)
   is
      File_Pool : U32 := None;
      D_In      : constant Deviation_Array := Deviations with Ghost;
      S_In      : constant Section_Array := Sections with Ghost;
      C_In      : constant Big := Counts.Deviation_Count with Ghost;

      procedure Try (R : Big; Which : Kind) with
        Pre  => Sections'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Scratch'First = 0
          and then Echo'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
          and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
          and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Maps'First = 0
          and then Entries'First = 0 and then Heap_Types'First = 0 and then Faults'First = 0 and then Dropped'First = 0
          and then R in Sections'Range and then Pool'Length <= U32_Last
          and then Fits_Counts (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
          and then Fits_Typed (Typed, Pools, Maps, Entries, Heap_Types, Faults, Opaques),
        Post => Fits_Counts (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
          and then Fits_Typed (Typed, Pools, Maps, Entries, Heap_Types, Faults, Opaques)
          and then Typed.Opaques = Typed'Old.Opaques
          and then Type_Rows_Added (Deviations'Old, Deviations, Counts'Old.Deviation_Count, Counts.Deviation_Count)
          and then Lw.Container_Relabel.Layout_Kept (Sections'Old, Sections)
      is
         Head      : constant Big := Big (Sections (R).Head);
         Content   : Span;
         Len       : Big;
         Base      : Big;
         Mark      : constant Tables := Counts;
         Entry_Mk  : constant Length := Typed.Entries;
         Fault     : Boolean;
         Has_Pool  : Boolean;
         New_Pool  : Type_Pool_Row;
         New_Map   : Type_Map_Row := (Section => 0, Form => 0, Pool => None, First => 0, Entries_First => 0,
                                      Entries_Count => 0);
         New_Heap  : Heap_Types_Row := (Section => 0, Form => 0, A => 0, B => 0, Pool => None, Words_First => 0,
                                        Words_Count => 0, Rest => Empty);
         Entry_Ct  : Length := Typed.Entries;
         S         : Sink;
         Fine      : Boolean;
         Diff      : Big;
      begin
         if State /= Ok or else Head >= Typed.Opaques or else Head >= Dropped'Length then
            return;
         end if;
         Content := Opaques (Head).Content;
         Base := Big (Content.First);
         Len := Big (Content.Len);
         if not Fits (Pool'Length, Base, Len) or else Len > Scratch'Length or else Len > Echo'Length then
            State := No_Room;
            return;
         end if;
         Copy_Content (Pool, Base, Len, Scratch);
         Counts.Pending_Count := 0;
         Decode_Opaque
           (Which, Scratch (0 .. Len - 1), Base, U32 (R), File_Pool, U32 (Typed.Pools), Types, Words, Texts, Deviations,
            Pend_Row, Pend_At, Pend_End, Counts, Entries, Entry_Ct, New_Pool, New_Map, New_Heap, Has_Pool, Fault,
            State);
         if State /= Ok then
            return;
         end if;
         if Fault then
            Counts := Mark;
            Add_Fault (Faults, Typed, R, 0, Reason_Of (Which), State);
            return;
         end if;
         if (Has_Pool and then Typed.Pools >= Pools'Length)
           or else (Which = Map_Kind and then Typed.Maps >= Maps'Length)
           or else (Which = Heap_Types_Kind and then Typed.Heap_Types >= Heap_Types'Length)
         then
            State := No_Room;
            return;
         end if;
         if Has_Pool then
            Pools (Typed.Pools) := New_Pool;
         end if;
         if Which = Map_Kind then
            Maps (Typed.Maps) := New_Map;
         elsif Which = Heap_Types_Kind then
            Heap_Types (Typed.Heap_Types) := New_Heap;
         end if;
         if Counts.Type_Count < Mark.Type_Count or else Counts.Deviation_Count < Mark.Deviation_Count then
            State := No_Room;
            return;
         end if;
         Index_New_Types (Deviations, Type_Dev, Mark, Counts, Fine);
         if not Fine then
            State := No_Room;
            return;
         end if;
         Reencode
           (Which, Types (0 .. Counts.Type_Count - 1), Words (0 .. Counts.Word_Count - 1),
            Texts (0 .. Counts.Text_Count - 1), Pool, Deviations (0 .. Counts.Deviation_Count - 1), Type_Dev,
            Pools (0 .. Typed.Pools - (if Has_Pool then 0 else 1)), Entries (0 .. Entry_Ct - 1), New_Pool, New_Map,
            New_Heap, Echo (0 .. Len - 1), S);
         Diff := Same_Prefix (Echo, Scratch, Len, S.Pos);
         if not S.Ok or else S.Pos /= Len or else Diff /= Len then
            Counts := Mark;
            Typed.Entries := Entry_Mk;
            Add_Fault (Faults, Typed, R, Diff, Reencode_Differs, State);
            return;
         end if;
         Typed.Entries := Entry_Ct;
         if Has_Pool then
            if Which = Pool_Kind then
               Sections (R).Body_Table := Code (T_Type_Pool);
               Sections (R).Head := U32 (Typed.Pools);
               if File_Pool = None then
                  File_Pool := U32 (Typed.Pools);
               end if;
            end if;
            Typed.Pools := Typed.Pools + 1;
         end if;
         if Which = Map_Kind then
            Sections (R).Body_Table := Code (T_Type_Map);
            Sections (R).Head := U32 (Typed.Maps);
            Typed.Maps := Typed.Maps + 1;
         elsif Which = Heap_Types_Kind then
            Sections (R).Body_Table := Code (T_Heap_Types);
            Sections (R).Head := U32 (Typed.Heap_Types);
            Typed.Heap_Types := Typed.Heap_Types + 1;
         end if;
         Dropped (Head) := 1;
      end Try;

      Kept : Big := 0;
   begin
      if Typed.Opaques > Dropped'Length then
         State := No_Room;
         return;
      end if;
      for O in 0 .. Typed.Opaques - 1 loop
         Dropped (O) := 0;
      end loop;
      for Which in Kind loop
         pragma Loop_Invariant (Fits_Counts (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                and then Fits_Typed (Typed, Pools, Maps, Entries, Heap_Types, Faults, Opaques)
                                and then Typed.Opaques = Typed'Loop_Entry.Opaques);
         pragma Loop_Invariant
           (Type_Rows_Added (D_In, Deviations, C_In, Counts.Deviation_Count)
            and then Lw.Container_Relabel.Layout_Kept (S_In, Sections));
         for R in Sections'Range loop
            pragma Loop_Invariant (Fits_Counts (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                   and then Fits_Typed (Typed, Pools, Maps, Entries, Heap_Types, Faults, Opaques)
                                   and then Typed.Opaques = Typed'Loop_Entry.Opaques);
            pragma Loop_Invariant
              (Type_Rows_Added (D_In, Deviations, C_In, Counts.Deviation_Count)
               and then Lw.Container_Relabel.Layout_Kept (S_In, Sections));
            if Sections (R).Body_Table = Code (T_Opaque)
              and then Sections (R).Tag = Tag_Of (Which)
            then
               Try (R, Which);
            end if;
         end loop;
      end loop;
      if State /= Ok then
         return;
      end if;
      if Typed.Opaques > Renumber'Length then
         State := No_Room;
         return;
      end if;
      for O in 0 .. Typed.Opaques - 1 loop
         pragma Loop_Invariant (Kept in 0 .. O);
         Renumber (O) := U32 (Kept);
         if Dropped (O) = 0 then
            Opaques (Kept) := Opaques (O);
            Kept := Kept + 1;
         end if;
      end loop;
      for R in Sections'Range loop
         pragma Loop_Invariant (Lw.Container_Relabel.Layout_Kept (S_In, Sections));
         if Sections (R).Body_Table = Code (T_Opaque) and then Big (Sections (R).Head) < Typed.Opaques then
            Sections (R).Head := Renumber (Big (Sections (R).Head));
         end if;
      end loop;
      Typed.Opaques := Kept;
   end Convert;

end Lw.Typed;
