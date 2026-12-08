with Lw.Row_Places; use Lw.Row_Places;
with Lw.Rules; use Lw.Rules;
with Lw.Octets;           use Lw.Octets;
with Lw.Declared_Read;    use Lw.Declared_Read;
with Lw.Declared_Decode;  use Lw.Declared_Decode;
with Lw.Declared_Encode;  use Lw.Declared_Encode;
with Lw.Declared_Tags;    use Lw.Declared_Tags;
with Lw.Declared_Layouts; use Lw.Declared_Layouts;
with Lw.Links;
with Lw.Flattened;        use Lw.Flattened;
with Lw.Data_Space;
with Lw.Bare_Tags;
with Lw.Variants;

package body Lw.Declared is

   Version_Len : constant := 4;
   Half        : constant := 2;
   Font_Size   : constant := 16;
   Chunk_Size  : constant := 12;
   Entry_Size  : constant := 8;
   Word_Len    : constant := 4;
   Icon_Bytes  : constant := 40;
   List_Head   : constant := 8;
   Fixup_Size  : constant := 12;
   Link_Head   : constant := 6;

   function Texty (Tag : U32) return Boolean is
     (Tag = Titl or else Tag = Strg or else Tag = Hlpt or else Tag = Hlpp or else Tag = Dllp or else Tag = Menu_Path
      or else Tag = Libn
      or else Tag = Cpst or else Tag = Cpsp or else Tag = Ccst or else Tag = Vins or else Tag = Bkmk
      or else Tag = Trec or else Tag = Conp or else Tag = Cpc2 or else Tag = Cpd2 or else Tag = Fptd or else Tag = Hlpw
      or else Tag = Lpth or else Tag = Hbuf or else Tag = String_List);

   function Numbered (Tag : U32) return Boolean is
     (Tag = Muid or else Tag = Cnst or else Tag = Lpin or else Tag = Ipsr or else Tag = Fpse or else Tag = Bdse
      or else Tag = Dldr or else Tag = Vpdp or else Tag = Cout or else Tag = Nuid or else Tag = Suid
      or else Tag = Bnid or else Tag = Fpex or else Tag = Bdex or else Tag = Picc or else Tag = Cpmp
      or else Tag = Gcdi or else Tag = Bfal or else Tag = Vits or else Tag = Bdts or else Tag = Fpts or else Tag = Prt
      or else Tag = Bkmk or else Tag = Gcpr or else Tag = Flag or else Tag = Hlpx or else Tag = Hlpu or else Tag = Palm
      or else Tag = Fprt);

   function Pictured (Tag : U32) return Boolean is (Tag = Dsim or else Tag = Mngi);

   function Entry_Bound (Sections : Section_Array; Opaques : Opaque_Array) return Big with
     Pre => Sections'First = 0 and then Opaques'First = 0,
     Post => Entry_Bound'Result in 0 .. U32_Last
   is
      Bound : Big := 0;
      Head  : Big;
   begin
      for R in Sections'Range loop
         pragma Loop_Invariant (Bound in 0 .. U32_Last);
         Head := Big (Sections (R).Head);
         if Sections (R).Tag = Tag_Tm80 and then Sections (R).Body_Table = Code (T_Opaque) and then Head < Opaques'Length
         then
            Bound := Big'Max (Bound, Big (Opaques (Head).Content.Len) / Half + 1);
         end if;
      end loop;
      return Bound;
   end Entry_Bound;

   procedure Room (Sections : Section_Array; Opaques : Opaque_Array; Need : out Need_Table; Widest : out Big) is
      Tag  : U32;
      Len  : Big;
      Head : Big;

      procedure More (T : Table_Id; By : Big) with
        Pre  => T in Need_Table'Range and then By in 0 .. U32_Last + 2
          and then (for all U in Need_Table'Range => Need (U) in 0 .. U32_Last),
        Post => (for all U in Need_Table'Range => Need (U) in 0 .. U32_Last)
      is
      begin
         Need (T) := Big'Min (Need (T) + By, U32_Last);
      end More;
      Map_Bound : constant Big := Entry_Bound (Sections, Opaques);
   begin
      Need := [others => 0];
      Widest := 0;
      for R in Sections'Range loop
         pragma Loop_Invariant ((for all T in Need_Table'Range => Need (T) in 0 .. U32_Last)
                                and then Widest in 0 .. U32_Last);
         Tag := Sections (R).Tag;
         Head := Big (Sections (R).Head);
         if Sections (R).Body_Table = Code (T_Opaque) and then Head < Opaques'Length then
            Len := Big (Opaques (Head).Content.Len);
            Widest := Big'Max (Widest, Len);
            More (T_Fault, Half);
            if Tag = Tag_Vctp or else Tag = Tag_Tm80 or else Tag = Tag_Dthp then
               More (T_Type, Len / Half + 1);
               More (T_Word, Len / Half + 1);
               More (T_Text, Len + 1);
               More (T_Deviation, Len / Half + 1);
               More (T_Type_Map_Entry, Len / Half + 1);
               More (T_Type_Pool, 1);
               More (T_Type_Map, 1);
               More (T_Heap_Types, 1);
            end if;
            for T in Declared_Head loop
               pragma Loop_Invariant ((for all U in Need_Table'Range => Need (U) in 0 .. U32_Last));
               More (T, 1);
            end loop;
            More (T_Picture, 1);
            if Texty (Tag) or else Numbered (Tag) then
               More (T_Word, Len / Half + Half);
               More (T_Text, Len + 1);
               More (T_Type, Len / Half + 1);
               More (T_Deviation, Len / Half + 1);
               More (T_Type_Pool, 1);
            end if;
            if Tag = Lw.Data_Space.Tag_Dfds then
               More (T_Data_Space, 1);
               More (T_Data_Slot, Map_Bound);
               More (T_Type, Len / Half + 1);
               More (T_Word, Len / Half + 1);
               More (T_Text, Len + 1);
               More (T_Deviation, Len / Half + 1);
            end if;
            if Tag = Str then
               More (T_Type_Pool, Len / Entry_Size + 1);
               More (T_Variant, Len / Entry_Size + 1);
               More (T_Type, Len / Half + 1);
               More (T_Word, Len / Half + 1);
               More (T_Text, Len + 1);
               More (T_Deviation, Len / Half + 1);
            end if;
            if Tag = Vits or else Tag = Bdts or else Tag = Fpts then
               More (T_Word, Len / Half + 1);
               More (T_Type_Pool, Len / Entry_Size + 1);
               More (T_Variant, Len / Entry_Size + 1);
               More (T_Icon_Edit, Len / Icon_Bytes + 1);
               More (T_Icon_Layer, Len / Icon_Bytes + 1);
            end if;
            if Lw.Links.Is_Link (Tag) then
               More (T_Word, Len / Half + 1);
               More (T_Text, Len + 1);
               More (T_Link_List, 1);
               More (T_Link, Len / Link_Head + 1);
               More (T_Link_Part, Len + 1);
               More (T_Deviation, Half);
            end if;
            if Tag = Vicd then
               More (T_Code_Region, Len / Word_Len + 1);
               More (T_Code_Import, Len / List_Head + 1);
               More (T_Code_Fixup, Len / Fixup_Size + 1);
               More (T_Text, Len / Word_Len + 1);
            end if;
            if Tag = Ftab then
               More (T_Font, Len / Font_Size + 1);
            elsif Pictured (Tag) then
               More (T_Picture_Chunk, Len / Chunk_Size + 1);
            elsif Tag = Vits or else Tag = Bdts or else Tag = Fpts then
               More (T_Tag_Entry, Len / Entry_Size + 1);
            elsif Tag = Bfal or else Tag = Gcdi then
               More (T_Number_Record, Len + 1);
            elsif Tag = Wemf then
               More (T_Metafile_Record, Len / Entry_Size + 1);
               More (T_Word, Len / Word_Len + 1);
            elsif Tag = Bdhc or else Tag = Fphc then
               More (T_Word, Len / Half + 1);
            end if;
         end if;
      end loop;
   end Room;

   function Own_Version (Sections : Section_Array; Opaques : Opaque_Array; Pool : Byte_Array) return Version_Context with
     Pre => Sections'First = 0 and then Opaques'First = 0 and then Pool'First = 0,
     Global => null
   is
      Head : Big;
      C    : Span;
   begin
      for R in Sections'Range loop
         if Sections (R).Tag = Vers then
            Head := Big (Sections (R).Head);
            if Sections (R).Body_Table /= Code (T_Opaque) or else Head >= Opaques'Length then
               return (Known => False, Value => 0);
            end if;
            C := Opaques (Head).Content;
            if Big (C.Len) < Version_Len or else not Fits (Pool'Length, Big (C.First), Version_Len) then
               return (Known => False, Value => 0);
            end if;
            return (Known => True, Value => Be32 (Pool, Big (C.First)));
         end if;
      end loop;
      return (Known => False, Value => 0);
   end Own_Version;

   function Governing
     (Sections : Section_Array; R : Big; Own : Version_Context; File_Kind : U32; Inner : U32_Array)
      return Version_Context
   with Pre => Sections'First = 0 and then Inner'First = 0 and then R in Sections'Range
   is
      Head : Big;
   begin
      if File_Kind /= Lvar then
         return Own;
      end if;
      for K in Sections'Range loop
         if Sections (K).Tag = Ucrf and then Sections (K).Id = Sections (R).Id then
            Head := Big (Sections (K).Head);
            if Sections (K).Body_Table /= Code (T_File) or else Head < 0 or else Head >= Inner'Length / 2 then
               return (Known => False, Value => 0);
            end if;
            return (Known => Inner (2 * Head) /= 0, Value => Inner (2 * Head + 1));
         end if;
      end loop;
      return (Known => False, Value => 0);
   end Governing;

   procedure Encode_Body
     (S_Row      : Section_Row;
      Pool       : Byte_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Store      : Byte_Array;
      Where      : Region_Map;
      Types      : Type_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Base       : Big;
      Target     : in out Byte_Array;
      Marks      : in out Extent_Array;
      S          : in out Sink)
   is
      Start : constant Big := S.Pos;
   begin
      if not Is_Stored_Head (S_Row.Body_Table) then
         S.Ok := False;
         return;
      end if;
      if S_Row.Body_Table = Code (T_Link_List) then
         Lw.Links.Encode (Big (S_Row.Head), Pool, Words, Texts, Store, Where, Deviations, Base, Target, Marks, S);
      elsif S_Row.Body_Table = Code (T_Data_Space) then
         Lw.Data_Space.Encode (Big (S_Row.Head), Pool, Store, Where, Base, Target, Marks, S);
      else
         Encode (Table_Id'Val (S_Row.Body_Table), Big (S_Row.Head), Pool, Words, Texts, Store, Where, Types, Deviations,
                 Type_Dev, Pools, Base, Target, Marks, S);
      end if;
      Mark (Marks, S, Base, Table_Id'Val (S_Row.Body_Table), Big (S_Row.Head), Start, S.Pos - Start);
   end Encode_Body;

   procedure Add_Fault
     (Faults : in out Fault_Array; Typed : in out Typed_Counts; Section : Big; At_Offset : Big; Reason : Fault_Reason;
      State  : in out Status)
   with
     Pre  => Faults'First = 0 and then Typed.Faults <= Faults'Length,
     Post => Typed.Faults <= Faults'Length and then Typed.Pools = Typed'Old.Pools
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

   type Marks_Of is array (Stored) of Big;

   procedure Restore (Where : in out Region_Map; Saved : Marks_Of) with
     Global => null
   is
   begin
      for T in Stored loop
         if Saved (T) in 0 .. Count (Where, T) then
            Truncate (Where, T, Saved (T));
         end if;
      end loop;
   end Restore;

   function Within
     (Types : Type_Array; Words : Word_Array; Texts : Text_Array; Deviations : Deviation_Array; Pend_Row : U32_Array;
      Pools : Pool_Array; Faults : Fault_Array; Counts : Tables; Typed : Typed_Counts) return Boolean
   is
     (Types'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Deviations'First = 0
       and then Pend_Row'First = 0 and then Pools'First = 0 and then Faults'First = 0
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
      and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
      and then Counts.Pending_Count <= Pend_Row'Length
      and then Typed.Pools <= Pools'Length and then Typed.Faults <= Faults'Length);

   procedure Echo_Check
     (Probe      : Section_Row;
      Pool       : Byte_Array;
      Lo         : Big;
      Len        : Big;
      Words      : Word_Array;
      Texts      : Text_Array;
      Store      : Byte_Array;
      Where      : Region_Map;
      Types      : Type_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Echo       : in out Byte_Array;
      Diff       : out Big;
      Same       : out Boolean)
   with
     Pre => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Store'First = 0
       and then Types'First = 0 and then Deviations'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0
       and then Echo'First = 0 and then Fits (Pool'Length, Lo, Len) and then Len <= Echo'Length
   is
      S        : Sink := (Pos => 0, Ok => True, Writing => True, Recording => False, Mark_Count => 0);
      No_Marks : Extent_Array (0 .. 0) := [(Table => 0, Field => No_Field, Row => 0, Start => 0, Len => 0)];
   begin
      Encode_Body
        (Probe, Pool, Words, Texts, Store, Where, Types, Deviations, Type_Dev, Pools, 0, Echo (0 .. Len - 1), No_Marks, S);
      Diff := 0;
      while Diff < Len and then Diff < S.Pos and then Echo (Diff) = Pool (Lo + Diff) loop
         pragma Loop_Invariant (Diff in 0 .. Len - 1);
         pragma Loop_Variant (Increases => Diff);
         Diff := Diff + 1;
      end loop;
      Same := S.Ok and then S.Pos = Len and then Diff = Len and then No_Marks (0).Len = 0;
   end Echo_Check;

   procedure Try_Link
     (Sections : in out Section_Array;
      Opaques : Opaque_Array;
      Pool : Byte_Array;
      Echo : in out Byte_Array;
      Types : Type_Array;
      Words : in out Word_Array;
      Texts : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row : U32_Array;
      Type_Dev : U32_Array;
      Pools : Pool_Array;
      Faults : in out Fault_Array;
      Dropped : in out Byte_Array;
      Store : in out Byte_Array;
      Where : in out Region_Map;
      File_Kind : U32;
      Inner : U32_Array;
      Counts : in out Tables;
      Typed : in out Typed_Counts;
      State : in out Status;
      Own : Version_Context;
      R : Big)
   with
     Pre  => Sections'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Echo'First = 0
       and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Deviations'First = 0
       and then Type_Dev'First = 0 and then Pools'First = 0 and then Faults'First = 0 and then Dropped'First = 0
       and then Store'First = 0 and then Inner'First = 0 and then R in Sections'Range
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length
       and then Typed.Pools <= Pools'Length and then Typed.Faults <= Faults'Length
       and then Typed.Opaques <= Opaques'Length,
     Post => Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length
       and then Typed.Pools <= Pools'Length and then Typed.Faults <= Faults'Length
       and then Typed.Opaques = Typed'Old.Opaques
   is
      Head     : constant Big := Big (Sections (R).Head);
      Content  : Span;
      Lo       : Big;
      Len      : Big;
      Mark     : constant Tables := Counts;
      Saved    : Marks_Of;
      F        : Fill;
      Dev      : Big := Counts.Deviation_Count;
      Row      : Big;
      Stop     : Big;
      Result   : Lw.Links.Outcome;
      V        : constant Version_Context := Governing (Sections, R, Own, File_Kind, Inner);
      Diff     : Big;
      Same     : Boolean;
      Probe    : Section_Row;
   begin
      if State /= Ok or else Head >= Typed.Opaques or else Head >= Dropped'Length then
         return;
      end if;
      Content := Opaques (Head).Content;
      Lo := Big (Content.First);
      Len := Big (Content.Len);
      if not Fits (Pool'Length, Lo, Len) or else Len > Echo'Length then
         State := No_Room;
         return;
      end if;
      for T in Stored loop
         Saved (T) := Count (Where, T);
      end loop;
      F := (Words => Counts.Word_Count, Texts => Counts.Text_Count);
      Lw.Links.Decode
        (Pool, Lo, Len, U32 (R), V.Known, V.Value, Words, Texts, Store, Where, F, Deviations, Dev, Row, Stop,
         Result);
      Counts.Word_Count := F.Words;
      Counts.Text_Count := F.Texts;
      Counts.Deviation_Count := Dev;
      case Result is
         when Lw.Links.No_Room =>
            State := No_Room;
            return;
         when Lw.Links.Undecoded =>
            Restore (Where, Saved);
            Counts := Mark;
            Add_Fault (Faults, Typed, R, 0, Link_Undecoded, State);
            return;
         when Lw.Links.Decoded =>
            null;
      end case;
      if Row not in 0 .. U32_Last then
         State := No_Room;
         return;
      end if;
      Probe := Sections (R);
      Probe.Body_Table := Code (T_Link_List);
      Probe.Head := U32 (Row);
      Echo_Check
        (Probe, Pool, Lo, Len, Words (0 .. Counts.Word_Count - 1), Texts (0 .. Counts.Text_Count - 1), Store, Where,
         Types (0 .. Counts.Type_Count - 1), Deviations (0 .. Counts.Deviation_Count - 1), Type_Dev,
         Pools (0 .. Typed.Pools - 1), Echo, Diff, Same);
      if not Same then
         Restore (Where, Saved);
         Counts := Mark;
         Add_Fault (Faults, Typed, R, Diff, Reencode_Differs, State);
         return;
      end if;
      Sections (R).Body_Table := Code (T_Link_List);
      Sections (R).Head := U32 (Row);
      Dropped (Head) := 1;
      if Stop >= 0 then
         Add_Fault (Faults, Typed, R, Stop, Link_Stopped, State);
      end if;
   end Try_Link;



   procedure Pool_Branch
     (Data       : Byte_Array;
      Lo         : Big;
      R          : Big;
      Inline     : Boolean;
      Mark       : Tables;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Counts     : in out Tables;
      Typed      : in out Typed_Counts;
      State      : in out Status;
      Row        : out Big;
      Fault      : out Boolean)
   with
     Pre  => Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Lo in 0 .. U32_Last
       and then Data'Length <= U32_Last - Lo and then R in 0 .. U32_Last
       and then Fits_Tables (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Typed.Pools <= Pools'Length,
     Post => Fits_Tables (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Typed.Pools <= Pools'Length and then Typed.Faults = Typed'Old.Faults
       and then Typed.Opaques = Typed'Old.Opaques
   is
      New_Pool : Type_Pool_Row;
      Image    : Row_Image;
      Added    : Boolean;
   begin
      Row := 0;
      Counts.Pending_Count := 0;
      Decode_Pool
        (Data, Lo, U32 (R), (if Inline then Inline_Grammar else Pool_Grammar), Types, Words,
         Texts, Deviations, Pend_Row, Pend_At, Pend_End, Counts, New_Pool, Fault, State);
      if State /= Ok then
         return;
      end if;
      if Fault then
         return;
      end if;
      if Typed.Pools >= Pools'Length or else Counts.Type_Count > Type_Dev'Length
        or else Counts.Type_Count < Mark.Type_Count or else Counts.Deviation_Count < Mark.Deviation_Count
      then
         State := No_Room;
         return;
      end if;
      Pools (Typed.Pools) := New_Pool;
      Typed.Pools := Typed.Pools + 1;
      for T in Mark.Type_Count .. Counts.Type_Count - 1 loop
         Type_Dev (T) := None;
      end loop;
      for D in Mark.Deviation_Count .. Counts.Deviation_Count - 1 loop
         if Deviations (D).Rule = Code (Type_Length) and then Big (Deviations (D).Row) < Counts.Type_Count
           and then Big (Deviations (D).Row) >= Mark.Type_Count
         then
            Type_Dev (Big (Deviations (D).Row)) := U32 (D);
         end if;
      end loop;
      Image := Blank;
      Set_Field (Image, T_Type_Ref, Section_Slot, U32 (R));
      Set_Field (Image, T_Type_Ref, Form_Slot, Form_Code (Type_Ref_Form'Pos (Pool_Form)));
      Set_Field (Image, T_Type_Ref, Type_Ref_Slot (F_Pool), U32 (Typed.Pools - 1));
      Row := Count (Where, T_Type_Ref);
      Append (Store, Where, T_Type_Ref, Image, Added);
      if not Added then
         State := No_Room;
         return;
      end if;
   end Pool_Branch;

   type Decoded_As is (Kept, Left, Undone, Unpooled);

   procedure Decode_Section
     (Tag        : U32;
      R          : Big;
      V          : Version_Context;
      Pool       : Byte_Array;
      Lo         : Big;
      Len        : Big;
      Scratch    : in out Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Counts     : in out Tables;
      Typed      : in out Typed_Counts;
      State      : in out Status;
      Steps      : in out Step_Count;
      Head_T     : out Table_Id;
      Row        : out Big;
      Verdict    : out Decoded_As)
   with
     Pre  => Pool'First = 0 and then Scratch'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0 and then Store'First = 0
       and then R in 0 .. U32_Last and then Fits (Pool'Length, Lo, Len) and then Len <= Scratch'Length
       and then Fits_Tables (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Typed.Pools <= Pools'Length,
     Post => Fits_Tables (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Typed.Pools <= Pools'Length and then Typed.Faults = Typed'Old.Faults
       and then Typed.Opaques = Typed'Old.Opaques
   is
      Mark   : constant Tables := Counts;
      F      : Fill := (Words => Counts.Word_Count, Texts => Counts.Text_Count);
      Result : Outcome;
      Inline : Boolean;
      Fault  : Boolean;
   begin
      Verdict := Left;
      Decode (Tag, Pool, Lo, Len, U32 (R), V, Words, Texts, Store, Where, F, Head_T, Row, Result, Inline);
      Counts.Word_Count := F.Words;
      Counts.Text_Count := F.Texts;
      case Result is
         when Unknown_Tag =>
            return;
         when No_Room =>
            State := No_Room;
            return;
         when Faulted =>
            Verdict := Undone;
            return;
         when Needs_Pool =>
            for I in 0 .. Len - 1 loop
               Scratch (I) := Pool (Lo + I);
            end loop;
            Pool_Branch
              (Scratch (0 .. Len - 1), Lo, R, Inline, Mark, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End,
               Type_Dev, Pools, Store, Where, Counts, Typed, State, Row, Fault);
            if State /= Ok then
               return;
            end if;
            if Fault then
               Verdict := Unpooled;
               return;
            end if;
            Head_T := T_Type_Ref;
         when Needs_Walk =>
            for I in 0 .. Len - 1 loop
               Scratch (I) := Pool (Lo + I);
            end loop;
            Lw.Bare_Tags.Decode
              (Scratch (0 .. Len - 1), Pool,
               (Base => Lo, Section => U32 (R), Diagram => Tag /= Vits, Frame => Tag_Framing (V.Value), Version => V.Value),
               Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Type_Dev, Pools, Typed.Pools, Counts, Steps,
               Store, Where, Row, Result);
            case Result is
               when No_Room =>
                  State := No_Room;
                  return;
               when Decoded =>
                  Head_T := T_Tag_Store;
               when others =>
                  Verdict := Undone;
                  return;
            end case;
         when Needs_Variant =>
            for I in 0 .. Len - 1 loop
               Scratch (I) := Pool (Lo + I);
            end loop;
            Lw.Variants.Decode_Section
              (Scratch (0 .. Len - 1), Pool, Lo, U32 (R), V.Value, Types, Words, Texts, Deviations, Pend_Row, Pend_At,
               Pend_End, Type_Dev, Pools, Typed.Pools, Counts, Steps, Store, Where, Row, Result);
            case Result is
               when No_Room =>
                  State := No_Room;
                  return;
               when Decoded =>
                  Head_T := T_Variant;
               when others =>
                  Verdict := Undone;
                  return;
            end case;
         when Decoded =>
            null;
      end case;
      Verdict := Kept;
   end Decode_Section;

   procedure Try_Declared
     (Sections : in out Section_Array;
      Opaques : Opaque_Array;
      Pool : Byte_Array;
      Scratch : in out Byte_Array;
      Echo : in out Byte_Array;
      Types : in out Type_Array;
      Words : in out Word_Array;
      Texts : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row : in out U32_Array;
      Pend_At : in out U32_Array;
      Pend_End : in out U32_Array;
      Type_Dev : in out U32_Array;
      Pools : in out Pool_Array;
      Faults : in out Fault_Array;
      Dropped : in out Byte_Array;
      Store : in out Byte_Array;
      Where : in out Region_Map;
      File_Kind : U32;
      Inner : U32_Array;
      Counts : in out Tables;
      Typed : in out Typed_Counts;
      State : in out Status;
      Own : Version_Context;
      Steps : in out Step_Count;
      R : Big)
   with
     Pre  => Sections'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Scratch'First = 0
       and then Echo'First = 0 and then Pend_At'First = 0 and then Pend_End'First = 0 and then Type_Dev'First = 0
       and then Dropped'First = 0 and then Store'First = 0 and then Inner'First = 0 and then R in Sections'Range
       and then Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
       and then Pend_At'Length = Pend_Row'Length and then Pend_End'Length = Pend_Row'Length
       and then Typed.Opaques <= Opaques'Length,
     Post => Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
       and then Typed.Opaques = Typed'Old.Opaques
   is
      Head     : constant Big := Big (Sections (R).Head);
      Content  : Span;
      Lo       : Big;
      Len      : Big;
      Mark     : constant Tables := Counts;
      Pools_0  : constant Length := Typed.Pools;
      Saved    : Marks_Of;
      Head_T   : Table_Id;
      Row      : Big;
      Verdict  : Decoded_As;
      Diff     : Big;
      Same     : Boolean;
      Probe    : Section_Row;
      V        : constant Version_Context := Governing (Sections, R, Own, File_Kind, Inner);
   begin
      if State /= Ok or else Head >= Typed.Opaques or else Head >= Dropped'Length then
         return;
      end if;
      Content := Opaques (Head).Content;
      Lo := Big (Content.First);
      Len := Big (Content.Len);
      if not Fits (Pool'Length, Lo, Len) or else Len > Scratch'Length or else Len > Echo'Length then
         State := No_Room;
         return;
      end if;
      for T in Stored loop
         Saved (T) := Count (Where, T);
      end loop;
      Decode_Section
        (Sections (R).Tag, R, V, Pool, Lo, Len, Scratch, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End,
         Type_Dev, Pools, Store, Where, Counts, Typed, State, Steps, Head_T, Row, Verdict);
      case Verdict is
         when Left =>
            return;
         when Undone =>
            Restore (Where, Saved);
            Counts := Mark;
            Typed.Pools := Pools_0;
            Add_Fault (Faults, Typed, R, 0, Declared_Undecoded, State);
            return;
         when Unpooled =>
            Counts := Mark;
            Add_Fault (Faults, Typed, R, 0, Declared_Undecoded, State);
            return;
         when Kept =>
            null;
      end case;
      if Row not in 0 .. U32_Last then
         State := No_Room;
         return;
      end if;
      Probe := Sections (R);
      Probe.Body_Table := Code (Head_T);
      Probe.Head := U32 (Row);
      Echo_Check
        (Probe, Pool, Lo, Len, Words (0 .. Counts.Word_Count - 1), Texts (0 .. Counts.Text_Count - 1), Store, Where,
         Types (0 .. Counts.Type_Count - 1), Deviations (0 .. Counts.Deviation_Count - 1), Type_Dev,
         Pools (0 .. Typed.Pools - 1), Echo, Diff, Same);
      if not Same then
         Restore (Where, Saved);
         Counts := Mark;
         Typed.Pools := Pools_0;
         Add_Fault (Faults, Typed, R, Diff, Reencode_Differs, State);
         return;
      end if;
      Sections (R).Body_Table := Code (Head_T);
      Sections (R).Head := U32 (Row);
      Dropped (Head) := 1;
   end Try_Declared;

   procedure Put_Version (Version : out U32_Array; Own : Version_Context) with
     Pre => Version'Length = Version_Words
   is
   begin
      Version := [(if Own.Known then 1 else 0), Own.Value];
   end Put_Version;

   procedure Link_Pass
     (Sections : in out Section_Array;
      Opaques : Opaque_Array;
      Pool : Byte_Array;
      Echo : in out Byte_Array;
      Types : Type_Array;
      Words : in out Word_Array;
      Texts : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row : U32_Array;
      Type_Dev : U32_Array;
      Pools : Pool_Array;
      Faults : in out Fault_Array;
      Dropped : in out Byte_Array;
      Store : in out Byte_Array;
      Where : in out Region_Map;
      File_Kind : U32;
      Inner : U32_Array;
      Counts : in out Tables;
      Typed : in out Typed_Counts;
      State : in out Status;
      Own : Version_Context)
   with
     Pre  => Sections'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Echo'First = 0
       and then Type_Dev'First = 0 and then Dropped'First = 0 and then Store'First = 0 and then Inner'First = 0
       and then Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
       and then Typed.Opaques <= Opaques'Length,
     Post => Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
       and then Typed.Opaques = Typed'Old.Opaques
   is
   begin
      for R in Sections'Range loop
         pragma Loop_Invariant (Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
                                and then Typed.Opaques = Typed'Loop_Entry.Opaques);
         if Sections (R).Body_Table = Code (T_Opaque) and then Lw.Links.Is_Link (Sections (R).Tag) then
            Try_Link (Sections, Opaques, Pool, Echo, Types, Words, Texts, Deviations, Pend_Row, Type_Dev, Pools, Faults, Dropped, Store, Where, File_Kind, Inner, Counts, Typed, State, Own, R);
         end if;
      end loop;
   end Link_Pass;

   function Ordinal (Sections : Section_Array; R : Big) return Big with
     Pre  => Sections'First = 0 and then R in Sections'Range,
     Post => Ordinal'Result in 0 .. R
   is
      K : Big := 0;
   begin
      while K < R and then Sections (R - K - 1).Tag = Sections (R).Tag loop
         pragma Loop_Invariant (K in 0 .. R - 1);
         pragma Loop_Variant (Increases => K);
         K := K + 1;
      end loop;
      return K;
   end Ordinal;

   function Map_Of (Sections : Section_Array; Maps : Map_Array; R : Big) return Big with
     Pre  => Sections'First = 0 and then Maps'First = 0 and then R in Sections'Range,
     Post => Map_Of'Result = -1 or else Map_Of'Result in Maps'Range
   is
      Found : Big := -1;
      K     : constant Big := Ordinal (Sections, R);
      Owner : Big;
   begin
      for M in Maps'Range loop
         pragma Loop_Invariant (Found = -1 or else Found in Maps'First .. M - 1);
         Owner := Big (Maps (M).Section);
         if Owner < Sections'Length and then Ordinal (Sections, Owner) = K then
            Found := M;
         end if;
      end loop;
      return Found;
   end Map_Of;

   procedure Try_Data_Space
     (Sections : in out Section_Array;
      Opaques : Opaque_Array;
      Pool : Byte_Array;
      Scratch : in out Byte_Array;
      Echo : in out Byte_Array;
      Types : in out Type_Array;
      Words : in out Word_Array;
      Texts : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row : in out U32_Array;
      Pend_At : in out U32_Array;
      Pend_End : in out U32_Array;
      Type_Dev : U32_Array;
      Pools : Pool_Array;
      Maps : Map_Array;
      Entries : Entry_Array;
      Faults : in out Fault_Array;
      Dropped : in out Byte_Array;
      Store : in out Byte_Array;
      Where : in out Region_Map;
      Counts : in out Tables;
      Typed : in out Typed_Counts;
      State : in out Status;
      Own : Version_Context;
      Steps : in out Step_Count;
      R : Big)
   with
     Pre  => Sections'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Scratch'First = 0
       and then Echo'First = 0 and then Pend_At'First = 0 and then Pend_End'First = 0 and then Type_Dev'First = 0
       and then Maps'First = 0 and then Entries'First = 0 and then Dropped'First = 0 and then Store'First = 0
       and then R in Sections'Range
       and then Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
       and then Pend_At'Length = Pend_Row'Length and then Pend_End'Length = Pend_Row'Length
       and then Typed.Opaques <= Opaques'Length,
     Post => Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
       and then Typed.Opaques = Typed'Old.Opaques
   is
      Head     : constant Big := Big (Sections (R).Head);
      Map      : constant Big := Map_Of (Sections, Maps, R);
      Content  : Span;
      Lo       : Big;
      Len      : Big;
      Owner    : Big;
      Mark     : constant Tables := Counts;
      Saved    : Marks_Of;
      Row      : Big;
      Stop     : Big;
      Result   : Lw.Data_Space.Outcome;
      Diff     : Big;
      Same     : Boolean;
      Probe    : Section_Row;
   begin
      if State /= Ok or else Head >= Typed.Opaques or else Head >= Dropped'Length then
         return;
      end if;
      Owner := (if Map >= 0 then Big (Maps (Map).Pool) else -1);
      if not Own.Known or else Owner not in 0 .. Typed.Pools - 1 then
         Add_Fault (Faults, Typed, R, 0, Data_Space_No_Context, State);
         return;
      end if;
      Content := Opaques (Head).Content;
      Lo := Big (Content.First);
      Len := Big (Content.Len);
      if not Fits (Pool'Length, Lo, Len) or else Len > Scratch'Length or else Len > Echo'Length then
         State := No_Room;
         return;
      end if;
      for I in 0 .. Len - 1 loop
         Scratch (I) := Pool (Lo + I);
      end loop;
      for T in Stored loop
         Saved (T) := Count (Where, T);
      end loop;
      Lw.Data_Space.Decode
        (Scratch (0 .. Len - 1), Pool, Lo, U32 (R), (Map => Maps (Map), Pool => Pools (Owner), Version => Own.Value),
         Entries, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Counts, Steps,
         Store, Where, Row, Stop, Result);
      case Result is
         when Lw.Data_Space.No_Room =>
            State := No_Room;
            return;
         when Lw.Data_Space.Undecoded =>
            Restore (Where, Saved);
            Counts := Mark;
            Add_Fault (Faults, Typed, R, 0, Data_Space_Undecoded, State);
            return;
         when Lw.Data_Space.Decoded =>
            null;
      end case;
      if Row not in 0 .. U32_Last then
         State := No_Room;
         return;
      end if;
      Probe := Sections (R);
      Probe.Body_Table := Code (T_Data_Space);
      Probe.Head := U32 (Row);
      Echo_Check
        (Probe, Pool, Lo, Len, Words (0 .. Counts.Word_Count - 1), Texts (0 .. Counts.Text_Count - 1), Store, Where,
         Types (0 .. Counts.Type_Count - 1), Deviations (0 .. Counts.Deviation_Count - 1), Type_Dev,
         Pools (0 .. Typed.Pools - 1), Echo, Diff, Same);
      if not Same then
         Restore (Where, Saved);
         Counts := Mark;
         Add_Fault (Faults, Typed, R, Diff, Reencode_Differs, State);
         return;
      end if;
      Sections (R).Body_Table := Code (T_Data_Space);
      Sections (R).Head := U32 (Row);
      Dropped (Head) := 1;
      if Stop >= 0 then
         Add_Fault (Faults, Typed, R, Stop, Data_Space_Stopped, State);
      end if;
   end Try_Data_Space;

   procedure Data_Space_Pass
     (Sections : in out Section_Array;
      Opaques : Opaque_Array;
      Pool : Byte_Array;
      Scratch : in out Byte_Array;
      Echo : in out Byte_Array;
      Types : in out Type_Array;
      Words : in out Word_Array;
      Texts : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row : in out U32_Array;
      Pend_At : in out U32_Array;
      Pend_End : in out U32_Array;
      Type_Dev : U32_Array;
      Pools : Pool_Array;
      Maps : Map_Array;
      Entries : Entry_Array;
      Faults : in out Fault_Array;
      Dropped : in out Byte_Array;
      Store : in out Byte_Array;
      Where : in out Region_Map;
      Counts : in out Tables;
      Typed : in out Typed_Counts;
      State : in out Status;
      Own : Version_Context;
      Steps : in out Step_Count)
   with
     Pre  => Sections'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Scratch'First = 0
       and then Echo'First = 0 and then Pend_At'First = 0 and then Pend_End'First = 0 and then Type_Dev'First = 0
       and then Maps'First = 0 and then Entries'First = 0 and then Dropped'First = 0 and then Store'First = 0
       and then Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
       and then Pend_At'Length = Pend_Row'Length and then Pend_End'Length = Pend_Row'Length
       and then Typed.Opaques <= Opaques'Length,
     Post => Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
       and then Typed.Opaques = Typed'Old.Opaques
   is
   begin
      for R in Sections'Range loop
         pragma Loop_Invariant (Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
                                and then Typed.Opaques = Typed'Loop_Entry.Opaques);
         if Sections (R).Body_Table = Code (T_Opaque) and then Sections (R).Tag = Lw.Data_Space.Tag_Dfds then
            Try_Data_Space (Sections, Opaques, Pool, Scratch, Echo, Types, Words, Texts, Deviations, Pend_Row, Pend_At,
                            Pend_End, Type_Dev, Pools, Maps, Entries, Faults, Dropped, Store, Where, Counts, Typed,
                            State, Own, Steps, R);
         end if;
      end loop;
   end Data_Space_Pass;

   procedure Declared_Pass
     (Sections : in out Section_Array;
      Opaques : Opaque_Array;
      Pool : Byte_Array;
      Scratch : in out Byte_Array;
      Echo : in out Byte_Array;
      Types : in out Type_Array;
      Words : in out Word_Array;
      Texts : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row : in out U32_Array;
      Pend_At : in out U32_Array;
      Pend_End : in out U32_Array;
      Type_Dev : in out U32_Array;
      Pools : in out Pool_Array;
      Faults : in out Fault_Array;
      Dropped : in out Byte_Array;
      Store : in out Byte_Array;
      Where : in out Region_Map;
      File_Kind : U32;
      Inner : U32_Array;
      Counts : in out Tables;
      Typed : in out Typed_Counts;
      State : in out Status;
      Own : Version_Context;
      Steps : Step_Count)
   with
     Pre  => Sections'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Scratch'First = 0
       and then Echo'First = 0 and then Pend_At'First = 0 and then Pend_End'First = 0 and then Type_Dev'First = 0
       and then Dropped'First = 0 and then Store'First = 0 and then Inner'First = 0
       and then Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
       and then Pend_At'Length = Pend_Row'Length and then Pend_End'Length = Pend_Row'Length
       and then Typed.Opaques <= Opaques'Length,
     Post => Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
       and then Typed.Opaques = Typed'Old.Opaques
   is
      Left : Step_Count := Steps;
   begin
      for R in Sections'Range loop
         pragma Loop_Invariant (Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed)
                                and then Typed.Opaques = Typed'Loop_Entry.Opaques);
         if Sections (R).Body_Table = Code (T_Opaque) then
            Try_Declared (Sections, Opaques, Pool, Scratch, Echo, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Type_Dev, Pools, Faults, Dropped, Store, Where, File_Kind, Inner, Counts, Typed, State, Own, Left, R);
         end if;
      end loop;
   end Declared_Pass;

   procedure Compact
     (Sections : in out Section_Array;
      Opaques  : in out Opaque_Array;
      Dropped  : Byte_Array;
      Renumber : in out U32_Array;
      Live     : in out Length)
   with
     Pre  => Sections'First = 0 and then Opaques'First = 0 and then Dropped'First = 0 and then Renumber'First = 0
       and then Live <= Opaques'Length and then Live <= Dropped'Length and then Live <= Renumber'Length,
     Post => Live <= Live'Old
   is
      Kept : Big := 0;
   begin
      for O in 0 .. Live - 1 loop
         pragma Loop_Invariant (Kept in 0 .. O);
         Renumber (O) := U32 (Kept);
         if Dropped (O) = 0 then
            Opaques (Kept) := Opaques (O);
            Kept := Kept + 1;
         end if;
      end loop;
      for R in Sections'Range loop
         if Sections (R).Body_Table = Code (T_Opaque) and then Big (Sections (R).Head) < Live then
            Sections (R).Head := Renumber (Big (Sections (R).Head));
         end if;
      end loop;
      Live := Kept;
   end Compact;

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
      Maps       : Map_Array;
      Entries    : Entry_Array;
      Faults     : in out Fault_Array;
      Dropped    : in out Byte_Array;
      Renumber   : in out U32_Array;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      File_Kind  : U32;
      Inner      : U32_Array;
      Version    : out U32_Array;
      Counts     : in out Tables;
      Typed      : in out Typed_Counts;
      State      : in out Status)
   is
      Own         : constant Version_Context := Own_Version (Sections, Opaques (0 .. Typed.Opaques - 1), Pool);
      Map_Count   : constant Length := Typed.Maps;
      Entry_Count : constant Length := Typed.Entries;
      Steps       : Step_Count := Max_Steps;
   begin
      Put_Version (Version, Own);
      if Typed.Opaques > Dropped'Length or else Typed.Opaques > Renumber'Length then
         State := No_Room;
         return;
      end if;
      for O in 0 .. Typed.Opaques - 1 loop
         Dropped (O) := 0;
      end loop;
      Link_Pass (Sections, Opaques, Pool, Echo, Types, Words, Texts, Deviations, Pend_Row, Type_Dev, Pools, Faults,
                 Dropped, Store, Where, File_Kind, Inner, Counts, Typed, State, Own);
      Data_Space_Pass (Sections, Opaques, Pool, Scratch, Echo, Types, Words, Texts, Deviations, Pend_Row, Pend_At,
                       Pend_End, Type_Dev, Pools, Maps (0 .. Map_Count - 1), Entries (0 .. Entry_Count - 1), Faults,
                       Dropped, Store, Where, Counts, Typed, State, Own, Steps);
      Declared_Pass (Sections, Opaques, Pool, Scratch, Echo, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End,
                     Type_Dev, Pools, Faults, Dropped, Store, Where, File_Kind, Inner, Counts, Typed, State, Own, Steps);
      pragma Assert (Within (Types, Words, Texts, Deviations, Pend_Row, Pools, Faults, Counts, Typed));
      if State /= Ok then
         return;
      end if;
      Compact (Sections, Opaques, Dropped, Renumber, Typed.Opaques);
   end Convert;

   procedure Extents
     (Sections   : Section_Array;
      Pool       : Byte_Array;
      Words      : Word_Array;
      Texts      : Text_Array;
      Store      : Byte_Array;
      Where      : Region_Map;
      Types      : Type_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Pools      : Pool_Array;
      Sec_At     : in out U32_Array;
      Marks      : in out Extent_Array;
      Count      : in out Big;
      Ok         : out Boolean)
   is
      No_Bytes : Byte_Array (0 .. 0) := [0];
      Recorder : Sink;
      Row      : Big;
      Found    : constant Big := Count;
   begin
      Ok := Sections'Length <= Sec_At'Length;
      if not Ok then
         return;
      end if;
      for R in Sections'Range loop
         Sec_At (R) := None;
      end loop;
      for K in 0 .. Found - 1 loop
         Row := Big (Marks (K).Row);
         if Marks (K).Table = Code (T_Section) and then Marks (K).Field = No_Field and then Row < Sections'Length
           and then Marks (K).Start < None - Word_Size
         then
            Sec_At (Row) := Marks (K).Start + Word_Size;
         end if;
      end loop;
      for R in Sections'Range loop
         pragma Loop_Invariant (Count in 0 .. Marks'Length);
         if Is_Stored_Head (Sections (R).Body_Table) and then Sec_At (R) /= None then
            Recorder := (Pos => 0, Ok => True, Writing => False, Recording => True, Mark_Count => Count);
            Encode_Body (Sections (R), Pool, Words, Texts, Store, Where, Types, Deviations, Type_Dev, Pools,
                         Big (Sec_At (R)), No_Bytes, Marks, Recorder);
            Count := Recorder.Mark_Count;
            if not Recorder.Ok then
               Ok := False;
               return;
            end if;
         end if;
      end loop;
   end Extents;

end Lw.Declared;
