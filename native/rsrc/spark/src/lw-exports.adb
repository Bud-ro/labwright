with Lw.Build;
with Lw.Catalogue;
with Lw.Container;
with Lw.Container_Read;
with Lw.Envelope;
with Lw.Heap_Frame;
with Lw.Png;
with Lw.Emit;
with Lw.Validate;
with Lw.Edit_Order;
with Lw.Type_Write;
with Lw.Declared;
with Lw.Mark_Sort;
with Lw.Constant_Caps;
with Lw.Store;

package body Lw.Exports is

   use type Build.Status;
   use type Lw.Emit.Status;

   function Build_Code (S : Build.Status) return U32 is (U32 (Build.Status'Pos (S)));

   function Emit_Code (S : Lw.Emit.Status) return U32 is (U32 (Lw.Emit.Status'Pos (S)));

   procedure Layout_Of (Where : All_Words; Store_Len : U64; Lay : out Lw.Store.Region_Map; Fine : out Boolean) with
     Post => (if Fine then Counted (Store_Len))
   is
   begin
      Lay := [others => (First => 0, Cap => 0, Count => 0, Stop => 0)];
      Fine := Counted (Store_Len);
      if Fine then
         Lw.Store.From_Words (Where (0 .. Lw.Store.Where_Len - 1), Big (Store_Len), Lay, Fine);
      end if;
   end Layout_Of;

   function Larger (Left : U64; Right : U64) return U64 is (if Left > Right then Left else Right);

   procedure Png (File : All_Bytes; File_Len : U64; Found : out U32; Start : out U64; Len : out U64) is
      use type Lw.Png.Outcome;
      Result   : Lw.Png.Outcome;
      At_Image : Big;
      Image    : Big;
   begin
      Found := 0;
      Start := 0;
      Len := 0;
      if not Counted (File_Len) or else not Lw.Png.Is_Png (File (0 .. Last_Of (File_Len))) then
         return;
      end if;
      Lw.Png.Embedded (File (0 .. Last_Of (File_Len)), Result, At_Image, Image);
      Found := Lw.Png.Outcome_Codes (Result);
      if Result = Lw.Png.Found then
         Start := U64 (At_Image);
         Len := U64 (Image);
      end if;
   end Png;

   procedure Measure (Image : All_Bytes; Image_Len : U64; Section_Count : out U64; State : out U32) is
      Shape  : Lw.Container.Layout;
      Result : Build.Status;
   begin
      Section_Count := 0;
      if not Counted (Image_Len) then
         State := Build_Code (Build.Too_Large);
         return;
      end if;
      Lw.Container.Measure (Image (0 .. Last_Of (Image_Len)), Shape, Result);
      State := Build_Code (Result);
      if Result = Build.Ok then
         Section_Count := U64 (Shape.Section_Count);
      end if;
   end Measure;

   procedure Container
     (Image           : All_Bytes;
      Image_Len       : U64;
      Wrap            : U32;
      File            : out Rows.File_Row;
      Sections        : in out All_Sections;
      Section_Count   : U64;
      Stored_At       : in out All_Words;
      Stored_Len      : in out All_Words;
      Sec_Rel         : in out All_Words;
      Name_At         : in out All_Words;
      Order           : in out All_Words;
      Key             : in out All_Keys;
      Deviations      : in out All_Deviations;
      Deviation_Cap   : U64;
      Deviation_Count : in out U64;
      Pool            : in out All_Bytes;
      Pool_Cap        : U64;
      Pool_Len        : in out U64;
      Gap             : in out All_Words;
      Word8           : in out All_Words;
      Word16          : in out All_Words;
      By_Name         : in out All_Words;
      Firsts          : in out All_Words;
      Files           : out Container_Spec.File_Devs;
      Shape           : out Container_Spec.Frame;
      State           : out U32)
   is
      Devs   : Length;
      Used   : Length;
      Result : Build.Status;
   begin
      File := (Kind => 0, Creator => 0, Format => 0, Wrapper => 0);
      Files := [others => None];
      Shape := (Lead => 0, Info => 0, Blocks => 0, Named => 0, Names_Len => 0, Trailing => 0);
      if not (Counted (Image_Len) and then Counted (Section_Count) and then Section_Count < U64 (U32_Last)
              and then Counted (Deviation_Cap) and then Counted (Pool_Cap) and then Deviation_Count <= Deviation_Cap
              and then Pool_Len <= Pool_Cap)
      then
         State := Build_Code (Build.No_Room);
         return;
      end if;
      Devs := Length (Deviation_Count);
      Used := Length (Pool_Len);
      Lw.Container_Read.Read
        (Image (0 .. Last_Of (Image_Len)),
         (if Wrap = 0 then No_Wrapper else Png_Wrapper),
         File,
         Sections (0 .. Last_Of (Section_Count)),
         Stored_At (0 .. Last_Of (Section_Count)),
         Stored_Len (0 .. Last_Of (Section_Count)),
         Sec_Rel (0 .. Last_Of (Section_Count)),
         Name_At (0 .. Last_Of (Section_Count)),
         Order (0 .. Last_Of (Section_Count)),
         Key (0 .. Last_Of (Section_Count)),
         Deviations (0 .. Last_Of (Deviation_Cap)),
         Devs,
         Pool (0 .. Last_Of (Pool_Cap)),
         Used,
         Files,
         Gap (0 .. Last_Of (Section_Count)),
         Word8 (0 .. Last_Of (Section_Count)),
         Word16 (0 .. Last_Of (Section_Count)),
         By_Name (0 .. Last_Of (Section_Count)),
         Firsts (0 .. Big (Section_Count)),
         Shape,
         Result);
      Deviation_Count := U64 (Devs);
      Pool_Len := U64 (Used);
      State := Build_Code (Result);
   end Container;

   procedure Declared (Payload : All_Bytes; Payload_Len : U64; Is_Envelope : out U32; Len : out U64) is
      Is_One : Boolean;
      Size   : Big;
   begin
      Is_Envelope := 0;
      Len := 0;
      if not Counted (Payload_Len) then
         return;
      end if;
      Envelope.Declared (Payload (0 .. Last_Of (Payload_Len)), Is_One, Size);
      if Is_One then
         Is_Envelope := 1;
         Len := U64 (Size);
      end if;
   end Declared;

   procedure Magic (Content : All_Bytes; Content_Len : U64; Has : out U32) is
   begin
      Has := 0;
      if Counted (Content_Len) and then Lw.Container.Has_Magic (Content (0 .. Last_Of (Content_Len))) then
         Has := 1;
      end if;
   end Magic;

   procedure Frame
     (Content         : All_Bytes;
      Content_Len     : U64;
      Section         : U32;
      Heap_Index      : U32;
      Records         : in out All_Records;
      Record_Cap      : U64;
      Record_Count    : in out U64;
      Items           : in out All_Items;
      Item_Cap        : U64;
      Item_Count      : in out U64;
      Pool            : in out All_Bytes;
      Pool_Cap        : U64;
      Pool_Len        : in out U64;
      Deviations      : in out All_Deviations;
      Deviation_Cap   : U64;
      Deviation_Count : in out U64;
      Scopes          : in out All_Words;
      Scope_Cap       : U64;
      Heap            : out Heap_Row;
      Fault           : out Fault_Row;
      Faulted         : out U32;
      State           : out U32)
   is
      Recs     : Length;
      Its      : Length;
      Used     : Length;
      Devs     : Length;
      Result   : Build.Status := Build.Ok;
      Did_Stop : Boolean;
   begin
      Heap := (Section => Section, Records_First => 0, Records_Count => 0, Tail => Empty);
      Fault := (Section => Section, Offset => 0, Reason => 0);
      Faulted := 0;
      if not (Counted (Content_Len) and then Content_Len >= 4 and then Counted (Record_Cap)
              and then Counted (Item_Cap) and then Counted (Pool_Cap) and then Counted (Deviation_Cap)
              and then Counted (Scope_Cap) and then Record_Count <= Record_Cap and then Item_Count <= Item_Cap
              and then Pool_Len <= Pool_Cap and then Deviation_Count <= Deviation_Cap)
      then
         State := Build_Code (Build.No_Room);
         return;
      end if;
      Recs := Length (Record_Count);
      Its := Length (Item_Count);
      Used := Length (Pool_Len);
      Devs := Length (Deviation_Count);
      Heap_Frame.Frame
        (Content (0 .. Last_Of (Content_Len)),
         Section,
         Heap_Index,
         Records (0 .. Last_Of (Record_Cap)),
         Recs,
         Items (0 .. Last_Of (Item_Cap)),
         Its,
         Pool (0 .. Last_Of (Pool_Cap)),
         Used,
         Deviations (0 .. Last_Of (Deviation_Cap)),
         Devs,
         Scopes (0 .. Last_Of (Scope_Cap)),
         Heap,
         Fault,
         Did_Stop,
         Result);
      Record_Count := U64 (Recs);
      Item_Count := U64 (Its);
      Pool_Len := U64 (Used);
      Deviation_Count := U64 (Devs);
      Faulted := (if Did_Stop then 1 else 0);
      State := Build_Code (Result);
   end Frame;

   procedure Emit
     (File            : Rows.File_Row;
      Sections        : All_Sections;
      Section_Count   : U64;
      Deviations      : All_Deviations;
      Deviation_Count : U64;
      Heaps           : All_Heaps;
      Heap_Count      : U64;
      Records         : All_Records;
      Record_Count    : U64;
      Items           : All_Items;
      Item_Count      : U64;
      Opaques         : All_Opaques;
      Opaque_Count    : U64;
      Type_Rows       : All_Types;
      Type_Count      : U64;
      Word_Rows       : All_Word_Rows;
      Word_Count      : U64;
      Text_Rows       : All_Text_Rows;
      Text_Count      : U64;
      Pools           : All_Pools;
      Pool_Count      : U64;
      Maps            : All_Maps;
      Map_Count       : U64;
      Entries         : All_Entries;
      Entry_Count     : U64;
      Heap_Types      : All_Heap_Types;
      Heap_Types_Count : U64;
      Type_Dev        : in out All_Words;
      Pool            : All_Bytes;
      Pool_Len        : U64;
      Ext             : All_Bytes;
      Ext_Len         : U64;
      Ext_At          : All_Words;
      Ext_Size        : All_Words;
      Order           : in out All_Words;
      By_Name         : in out All_Words;
      Names           : in out All_Words;
      Sec_Rels        : in out All_Words;
      Gap_Dev         : in out All_Words;
      Word8_Dev       : in out All_Words;
      Word16_Dev      : in out All_Words;
      Payloads        : in out All_Words;
      Heap_Dev        : in out All_Words;
      Firsts          : in out All_Words;
      Scopes          : in out All_Words;
      Scope_Cap       : U64;
      Target          : in out All_Bytes;
      Target_Cap      : U64;
      Files           : out Container_Spec.File_Devs;
      Shape           : out Container_Spec.Frame;
      Total           : out U64;
      State           : out U32)
   is
      Size   : Big;
      Result : Lw.Emit.Status;
   begin
      Files := [others => None];
      Shape := (Lead => 0, Info => 0, Blocks => 0, Named => 0, Names_Len => 0, Trailing => 0);
      Total := 0;
      if not (Counted (Section_Count) and then Counted (Deviation_Count) and then Counted (Heap_Count)
              and then Counted (Record_Count) and then Counted (Item_Count) and then Counted (Opaque_Count)
              and then Counted (Type_Count) and then Counted (Word_Count) and then Counted (Text_Count)
              and then Counted (Pool_Count) and then Counted (Map_Count) and then Counted (Entry_Count)
              and then Counted (Heap_Types_Count) and then Counted (Pool_Len) and then Counted (Ext_Len) and then Counted (Scope_Cap)
              and then Counted (Target_Cap) and then Section_Count < U64 (U32_Last))
      then
         State := Emit_Code (Lw.Emit.Invalid);
         return;
      end if;
      Lw.Emit.Write
        (File,
         Sections (0 .. Last_Of (Section_Count)),
         Deviations (0 .. Last_Of (Deviation_Count)),
         Heaps (0 .. Last_Of (Heap_Count)),
         Records (0 .. Last_Of (Record_Count)),
         Items (0 .. Last_Of (Item_Count)),
         Opaques (0 .. Last_Of (Opaque_Count)),
         Type_Rows (0 .. Last_Of (Type_Count)),
         Word_Rows (0 .. Last_Of (Word_Count)),
         Text_Rows (0 .. Last_Of (Text_Count)),
         Pools (0 .. Last_Of (Pool_Count)),
         Maps (0 .. Last_Of (Map_Count)),
         Entries (0 .. Last_Of (Entry_Count)),
         Heap_Types (0 .. Last_Of (Heap_Types_Count)),
         Type_Dev (0 .. Last_Of (Type_Count)),
         Pool (0 .. Last_Of (Pool_Len)),
         Ext (0 .. Last_Of (Ext_Len)),
         Ext_At (0 .. Last_Of (Section_Count)),
         Ext_Size (0 .. Last_Of (Section_Count)),
         Order (0 .. Last_Of (Section_Count)),
         By_Name (0 .. Last_Of (Section_Count)),
         Names (0 .. Last_Of (Section_Count)),
         Sec_Rels (0 .. Last_Of (Section_Count)),
         Gap_Dev (0 .. Last_Of (Section_Count)),
         Word8_Dev (0 .. Last_Of (Section_Count)),
         Word16_Dev (0 .. Last_Of (Section_Count)),
         Payloads (0 .. Last_Of (Section_Count)),
         Heap_Dev (0 .. Last_Of (Heap_Count)),
         Firsts (0 .. Big (Section_Count)),
         Scopes (0 .. Last_Of (Scope_Cap)),
         Target (0 .. Last_Of (Target_Cap)),
         Files,
         Shape,
         Size,
         Result);
      if Size in 0 .. U32_Last + 1 then
         Total := U64 (Size);
      else
         Total := U64 (U32_Last) + 1;
      end if;
      State := Emit_Code (Result);
   end Emit;

   procedure Extents
     (Sections        : All_Sections;
      Section_Count   : U64;
      Deviations      : All_Deviations;
      Deviation_Count : U64;
      Heaps           : All_Heaps;
      Heap_Count      : U64;
      Records         : All_Records;
      Record_Count    : U64;
      Items           : All_Items;
      Item_Count      : U64;
      Opaques         : All_Opaques;
      Opaque_Count    : U64;
      Type_Rows       : All_Types;
      Type_Count      : U64;
      Word_Rows       : All_Word_Rows;
      Word_Count      : U64;
      Text_Rows       : All_Text_Rows;
      Text_Count      : U64;
      Pools           : All_Pools;
      Pool_Count      : U64;
      Maps            : All_Maps;
      Map_Count       : U64;
      Entries         : All_Entries;
      Entry_Count     : U64;
      Heap_Types      : All_Heap_Types;
      Heap_Types_Count : U64;
      Type_Dev        : in out All_Words;
      Pool            : All_Bytes;
      Pool_Len        : U64;
      Ext_Size        : All_Words;
      Order           : in out All_Words;
      By_Name         : in out All_Words;
      Names           : in out All_Words;
      Gap_Dev         : in out All_Words;
      Word8_Dev       : in out All_Words;
      Word16_Dev      : in out All_Words;
      Payloads        : in out All_Words;
      Heap_Dev        : in out All_Words;
      Sec_Rels        : in out All_Words;
      Firsts          : in out All_Words;
      Scopes          : in out All_Words;
      Scope_Cap       : U64;
      Marks           : in out All_Extents;
      Mark_Cap        : U64;
      Mark_Count      : out U64;
      State           : out U32)
   is
      Count  : Big;
      Result : Lw.Emit.Status;
   begin
      Mark_Count := 0;
      if not (Counted (Section_Count) and then Counted (Deviation_Count) and then Counted (Heap_Count)
              and then Counted (Record_Count) and then Counted (Item_Count) and then Counted (Opaque_Count)
              and then Counted (Type_Count) and then Counted (Word_Count) and then Counted (Text_Count)
              and then Counted (Pool_Count) and then Counted (Map_Count) and then Counted (Entry_Count)
              and then Counted (Heap_Types_Count) and then Counted (Pool_Len) and then Counted (Scope_Cap) and then Counted (Mark_Cap)
              and then Section_Count < U64 (U32_Last))
      then
         State := Emit_Code (Lw.Emit.Invalid);
         return;
      end if;
      Lw.Emit.Extents
        (Sections (0 .. Last_Of (Section_Count)),
         Deviations (0 .. Last_Of (Deviation_Count)),
         Heaps (0 .. Last_Of (Heap_Count)),
         Records (0 .. Last_Of (Record_Count)),
         Items (0 .. Last_Of (Item_Count)),
         Opaques (0 .. Last_Of (Opaque_Count)),
         Type_Rows (0 .. Last_Of (Type_Count)),
         Word_Rows (0 .. Last_Of (Word_Count)),
         Text_Rows (0 .. Last_Of (Text_Count)),
         Pools (0 .. Last_Of (Pool_Count)),
         Maps (0 .. Last_Of (Map_Count)),
         Entries (0 .. Last_Of (Entry_Count)),
         Heap_Types (0 .. Last_Of (Heap_Types_Count)),
         Type_Dev (0 .. Last_Of (Type_Count)),
         Pool (0 .. Last_Of (Pool_Len)),
         Ext_Size (0 .. Last_Of (Section_Count)),
         Order (0 .. Last_Of (Section_Count)),
         By_Name (0 .. Last_Of (Section_Count)),
         Names (0 .. Last_Of (Section_Count)),
         Gap_Dev (0 .. Last_Of (Section_Count)),
         Word8_Dev (0 .. Last_Of (Section_Count)),
         Word16_Dev (0 .. Last_Of (Section_Count)),
         Payloads (0 .. Last_Of (Section_Count)),
         Heap_Dev (0 .. Last_Of (Heap_Count)),
         Sec_Rels (0 .. Last_Of (Section_Count)),
         Firsts (0 .. Big (Section_Count)),
         Scopes (0 .. Last_Of (Scope_Cap)),
         Marks (0 .. Last_Of (Mark_Cap)),
         Count,
         Result);
      Mark_Count := U64 (Count);
      State := Emit_Code (Result);
   end Extents;

   procedure Heap_Body
     (Heap_Index      : U64;
      Heaps           : All_Heaps;
      Heap_Count      : U64;
      Records         : All_Records;
      Record_Count    : U64;
      Items           : All_Items;
      Item_Count      : U64;
      Deviations      : All_Deviations;
      Deviation_Count : U64;
      Pool            : All_Bytes;
      Pool_Len        : U64;
      Scopes          : in out All_Words;
      Scope_Cap       : U64;
      Target          : in out All_Bytes;
      Target_Cap      : U64;
      Total           : out U64;
      State           : out U32)
   is
      Size   : Big;
      Result : Lw.Emit.Status;
   begin
      Total := 0;
      if not (Counted (Heap_Index) and then Counted (Heap_Count) and then Counted (Record_Count)
              and then Counted (Item_Count) and then Counted (Deviation_Count) and then Counted (Pool_Len)
              and then Counted (Scope_Cap) and then Counted (Target_Cap))
      then
         State := Emit_Code (Lw.Emit.Invalid);
         return;
      end if;
      Lw.Emit.Heap_Body
        (Big (Heap_Index),
         Heaps (0 .. Last_Of (Heap_Count)),
         Records (0 .. Last_Of (Record_Count)),
         Items (0 .. Last_Of (Item_Count)),
         Deviations (0 .. Last_Of (Deviation_Count)),
         Pool (0 .. Last_Of (Pool_Len)),
         Scopes (0 .. Last_Of (Scope_Cap)),
         Target (0 .. Last_Of (Target_Cap)),
         Size,
         Result);
      if Size in 0 .. U32_Last + 1 then
         Total := U64 (Size);
      else
         Total := U64 (U32_Last) + 1;
      end if;
      State := Emit_Code (Result);
   end Heap_Body;

   function Bounded (Count : U64; Cap : U64) return Length with
     Pre  => Counted (Cap) and then Count <= Cap,
     Post => Bounded'Result = Big (Count) and then Bounded'Result <= Big (Cap)
   is
   begin
      return Length (Count);
   end Bounded;

   procedure Typed_Step
     (Sections         : in out All_Sections;
      Section_Count    : U64;
      Opaques          : in out All_Opaques;
      Opaque_Count     : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Scratch          : in out All_Bytes;
      Echo             : in out All_Bytes;
      Scratch_Cap      : U64;
      Type_Rows        : in out All_Types;
      Type_Cap         : U64;
      Type_Count       : U64;
      Word_Rows        : in out All_Word_Rows;
      Word_Cap         : U64;
      Word_Count       : U64;
      Text_Rows        : in out All_Text_Rows;
      Text_Cap         : U64;
      Text_Count       : U64;
      Deviations       : in out All_Deviations;
      Deviation_Cap    : U64;
      Deviation_Count  : U64;
      Pend_Row         : in out All_Words;
      Pend_At          : in out All_Words;
      Pend_End         : in out All_Words;
      Type_Dev         : in out All_Words;
      Pools            : in out All_Pools;
      Pool_Cap         : U64;
      Pool_Count       : U64;
      Maps             : in out All_Maps;
      Map_Cap          : U64;
      Map_Count        : U64;
      Entries          : in out All_Entries;
      Entry_Cap        : U64;
      Entry_Count      : U64;
      Heap_Types       : in out All_Heap_Types;
      Heap_Types_Cap   : U64;
      Heap_Types_Count : U64;
      Faults           : in out All_Faults;
      Fault_Cap        : U64;
      Fault_Count      : U64;
      Dropped          : in out All_Bytes;
      Renumber         : in out All_Words;
      Counts           : out Tables;
      Typed            : out Typed_Counts;
      Result           : out Build.Status)
   with
     Pre  => Counted (Section_Count) and then Counted (Opaque_Count) and then Counted (Pool_Len)
       and then Counted (Scratch_Cap) and then Counted (Type_Cap) and then Counted (Word_Cap)
       and then Counted (Text_Cap) and then Counted (Deviation_Cap) and then Counted (Pool_Cap)
       and then Counted (Map_Cap) and then Counted (Entry_Cap) and then Counted (Heap_Types_Cap)
       and then Counted (Fault_Cap)
       and then Type_Count <= Type_Cap and then Word_Count <= Word_Cap and then Text_Count <= Text_Cap
       and then Deviation_Count <= Deviation_Cap and then Pool_Count <= Pool_Cap
       and then Map_Count <= Map_Cap and then Entry_Count <= Entry_Cap
       and then Heap_Types_Count <= Heap_Types_Cap and then Fault_Count <= Fault_Cap
       and then Pool_Len <= U32_Last,
     Post => Counts.Type_Count <= Big (Type_Cap) and then Counts.Word_Count <= Big (Word_Cap)
       and then Counts.Text_Count <= Big (Text_Cap) and then Counts.Deviation_Count <= Big (Deviation_Cap)
       and then Counts.Pending_Count <= Big (Type_Cap)
       and then Typed.Pools <= Big (Pool_Cap) and then Typed.Faults <= Big (Fault_Cap)
       and then Typed.Maps <= Big (Map_Cap) and then Typed.Entries <= Big (Entry_Cap)
       and then Typed.Opaques <= Big (Opaque_Count)
   is
   begin
      Result := Build.Ok;
      Counts := (Type_Count => Bounded (Type_Count, Type_Cap), Word_Count => Bounded (Word_Count, Word_Cap),
                 Text_Count => Bounded (Text_Count, Text_Cap),
                 Deviation_Count => Bounded (Deviation_Count, Deviation_Cap), Pending_Count => 0);
      Typed := (Pools => Bounded (Pool_Count, Pool_Cap), Maps => Bounded (Map_Count, Map_Cap),
                Entries => Bounded (Entry_Count, Entry_Cap), Heap_Types => Bounded (Heap_Types_Count, Heap_Types_Cap),
                Faults => Bounded (Fault_Count, Fault_Cap), Opaques => Bounded (Opaque_Count, Opaque_Count));
      Lw.Typed.Convert
        (Sections (0 .. Last_Of (Section_Count)),
         Opaques (0 .. Last_Of (Opaque_Count)),
         Pool (0 .. Last_Of (Pool_Len)),
         Scratch (0 .. Last_Of (Scratch_Cap)),
         Echo (0 .. Last_Of (Scratch_Cap)),
         Type_Rows (0 .. Last_Of (Type_Cap)),
         Word_Rows (0 .. Last_Of (Word_Cap)),
         Text_Rows (0 .. Last_Of (Text_Cap)),
         Deviations (0 .. Last_Of (Deviation_Cap)),
         Pend_Row (0 .. Last_Of (Type_Cap)),
         Pend_At (0 .. Last_Of (Type_Cap)),
         Pend_End (0 .. Last_Of (Type_Cap)),
         Type_Dev (0 .. Last_Of (Type_Cap)),
         Pools (0 .. Last_Of (Pool_Cap)),
         Maps (0 .. Last_Of (Map_Cap)),
         Entries (0 .. Last_Of (Entry_Cap)),
         Heap_Types (0 .. Last_Of (Heap_Types_Cap)),
         Faults (0 .. Last_Of (Fault_Cap)),
         Dropped (0 .. Last_Of (Opaque_Count)),
         Renumber (0 .. Last_Of (Opaque_Count)),
         Counts,
         Typed,
         Result);
   end Typed_Step;

   procedure Declared_Step
     (Sections         : in out All_Sections;
      Section_Count    : U64;
      Opaques          : in out All_Opaques;
      Opaque_Count     : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Scratch          : in out All_Bytes;
      Echo             : in out All_Bytes;
      Scratch_Cap      : U64;
      Type_Rows        : in out All_Types;
      Type_Cap         : U64;
      Word_Rows        : in out All_Word_Rows;
      Word_Cap         : U64;
      Text_Rows        : in out All_Text_Rows;
      Text_Cap         : U64;
      Deviations       : in out All_Deviations;
      Deviation_Cap    : U64;
      Pend_Row         : in out All_Words;
      Pend_At          : in out All_Words;
      Pend_End         : in out All_Words;
      Type_Dev         : in out All_Words;
      Pools            : in out All_Pools;
      Pool_Cap         : U64;
      Maps             : All_Maps;
      Map_Cap          : U64;
      Entries          : All_Entries;
      Entry_Cap        : U64;
      Faults           : in out All_Faults;
      Fault_Cap        : U64;
      Dropped          : in out All_Bytes;
      Renumber         : in out All_Words;
      Store            : in out All_Bytes;
      Store_Len        : U64;
      Where            : in out All_Words;
      File_Kind        : U32;
      Inner            : All_Words;
      Inner_Len        : U64;
      Version          : in out All_Words;
      Counts           : in out Tables;
      Typed            : in out Typed_Counts;
      Result           : in out Build.Status;
      Fine             : out Boolean)
   with
     Pre => Counted (Section_Count) and then Counted (Opaque_Count) and then Counted (Pool_Len)
       and then Counted (Scratch_Cap) and then Counted (Type_Cap) and then Counted (Word_Cap)
       and then Counted (Text_Cap) and then Counted (Deviation_Cap) and then Counted (Pool_Cap)
       and then Counted (Fault_Cap)
       and then Counts.Type_Count <= Big (Type_Cap) and then Counts.Word_Count <= Big (Word_Cap)
       and then Counts.Text_Count <= Big (Text_Cap) and then Counts.Deviation_Count <= Big (Deviation_Cap)
       and then Counts.Pending_Count <= Big (Type_Cap)
       and then Typed.Pools <= Big (Pool_Cap) and then Typed.Faults <= Big (Fault_Cap)
       and then Counted (Map_Cap) and then Counted (Entry_Cap)
       and then Typed.Maps <= Big (Map_Cap) and then Typed.Entries <= Big (Entry_Cap)
       and then Typed.Opaques <= Big (Opaque_Count)
   is
      Lay : Lw.Store.Region_Map;
   begin
      Layout_Of (Where, Store_Len, Lay, Fine);
      if not Fine or else not Counted (Inner_Len) then
         Fine := False;
         return;
      end if;
      Lw.Declared.Convert
        (Sections (0 .. Last_Of (Section_Count)),
         Opaques (0 .. Last_Of (Opaque_Count)),
         Pool (0 .. Last_Of (Pool_Len)),
         Scratch (0 .. Last_Of (Scratch_Cap)),
         Echo (0 .. Last_Of (Scratch_Cap)),
         Type_Rows (0 .. Last_Of (Type_Cap)),
         Word_Rows (0 .. Last_Of (Word_Cap)),
         Text_Rows (0 .. Last_Of (Text_Cap)),
         Deviations (0 .. Last_Of (Deviation_Cap)),
         Pend_Row (0 .. Last_Of (Type_Cap)),
         Pend_At (0 .. Last_Of (Type_Cap)),
         Pend_End (0 .. Last_Of (Type_Cap)),
         Type_Dev (0 .. Last_Of (Type_Cap)),
         Pools (0 .. Last_Of (Pool_Cap)),
         Maps (0 .. Last_Of (Map_Cap)),
         Entries (0 .. Last_Of (Entry_Cap)),
         Faults (0 .. Last_Of (Fault_Cap)),
         Dropped (0 .. Last_Of (Opaque_Count)),
         Renumber (0 .. Last_Of (Opaque_Count)),
         Store (0 .. Last_Of (Store_Len)),
         Lay,
         File_Kind,
         Inner (0 .. Last_Of (Inner_Len)),
         Version (0 .. Lw.Declared.Version_Words - 1),
         Counts,
         Typed,
         Result);
      Lw.Store.Counts_To_Words (Lay, Where (0 .. Lw.Store.Where_Len - 1));
   end Declared_Step;

   procedure Convert
     (Sections         : in out All_Sections;
      Section_Count    : U64;
      Opaques          : in out All_Opaques;
      Opaque_Count     : in out U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Scratch          : in out All_Bytes;
      Echo             : in out All_Bytes;
      Scratch_Cap      : U64;
      Type_Rows        : in out All_Types;
      Type_Cap         : U64;
      Type_Count       : in out U64;
      Word_Rows        : in out All_Word_Rows;
      Word_Cap         : U64;
      Word_Count       : in out U64;
      Text_Rows        : in out All_Text_Rows;
      Text_Cap         : U64;
      Text_Count       : in out U64;
      Deviations       : in out All_Deviations;
      Deviation_Cap    : U64;
      Deviation_Count  : in out U64;
      Pend_Row         : in out All_Words;
      Pend_At          : in out All_Words;
      Pend_End         : in out All_Words;
      Type_Dev         : in out All_Words;
      Pools            : in out All_Pools;
      Pool_Cap         : U64;
      Pool_Count       : in out U64;
      Maps             : in out All_Maps;
      Map_Cap          : U64;
      Map_Count        : in out U64;
      Entries          : in out All_Entries;
      Entry_Cap        : U64;
      Entry_Count      : in out U64;
      Heap_Types       : in out All_Heap_Types;
      Heap_Types_Cap   : U64;
      Heap_Types_Count : in out U64;
      Faults           : in out All_Faults;
      Fault_Cap        : U64;
      Fault_Count      : in out U64;
      Dropped          : in out All_Bytes;
      Renumber         : in out All_Words;
      Store            : in out All_Bytes;
      Store_Len        : U64;
      Where            : in out All_Words;
      File_Kind        : U32;
      Inner            : All_Words;
      Inner_Len        : U64;
      Version          : in out All_Words;
      State            : out U32)
   is
      Counts : Tables;
      Typed  : Typed_Counts;
      Fine   : Boolean;
      Result : Build.Status;
   begin
      State := Build_Code (Build.No_Room);
      if not (Counted (Section_Count) and then Counted (Opaque_Count) and then Counted (Pool_Len)
              and then Counted (Scratch_Cap) and then Counted (Type_Cap) and then Counted (Word_Cap)
              and then Counted (Text_Cap) and then Counted (Deviation_Cap) and then Counted (Pool_Cap)
              and then Counted (Map_Cap) and then Counted (Entry_Cap) and then Counted (Heap_Types_Cap)
              and then Counted (Fault_Cap)
              and then Type_Count <= Type_Cap and then Word_Count <= Word_Cap and then Text_Count <= Text_Cap
              and then Deviation_Count <= Deviation_Cap and then Pool_Count <= Pool_Cap
              and then Map_Count <= Map_Cap and then Entry_Count <= Entry_Cap
              and then Heap_Types_Count <= Heap_Types_Cap and then Fault_Count <= Fault_Cap
              and then Pool_Len <= U32_Last)
      then
         return;
      end if;
      Typed_Step
        (Sections, Section_Count, Opaques, Opaque_Count, Pool, Pool_Len, Scratch, Echo, Scratch_Cap, Type_Rows, Type_Cap,
         Type_Count, Word_Rows, Word_Cap, Word_Count, Text_Rows, Text_Cap, Text_Count, Deviations, Deviation_Cap,
         Deviation_Count, Pend_Row, Pend_At, Pend_End, Type_Dev, Pools, Pool_Cap, Pool_Count, Maps, Map_Cap, Map_Count,
         Entries, Entry_Cap, Entry_Count, Heap_Types, Heap_Types_Cap, Heap_Types_Count, Faults, Fault_Cap, Fault_Count,
         Dropped, Renumber, Counts, Typed, Result);
      if Result = Build.Ok then
         Declared_Step
           (Sections, Section_Count, Opaques, Opaque_Count, Pool, Pool_Len, Scratch, Echo, Scratch_Cap, Type_Rows,
            Type_Cap, Word_Rows, Word_Cap, Text_Rows, Text_Cap, Deviations, Deviation_Cap, Pend_Row, Pend_At, Pend_End,
            Type_Dev, Pools, Pool_Cap, Maps, Map_Cap, Entries, Entry_Cap, Faults, Fault_Cap, Dropped, Renumber, Store,
            Store_Len, Where, File_Kind, Inner,
            Inner_Len, Version, Counts, Typed, Result, Fine);
         if not Fine then
            State := Build_Code (Build.No_Room);
            return;
         end if;
      end if;
      Type_Count := U64 (Counts.Type_Count);
      Word_Count := U64 (Counts.Word_Count);
      Text_Count := U64 (Counts.Text_Count);
      Deviation_Count := U64 (Counts.Deviation_Count);
      Pool_Count := U64 (Typed.Pools);
      Map_Count := U64 (Typed.Maps);
      Entry_Count := U64 (Typed.Entries);
      Heap_Types_Count := U64 (Typed.Heap_Types);
      Fault_Count := U64 (Typed.Faults);
      Opaque_Count := U64 (Typed.Opaques);
      State := Build_Code (Result);
   end Convert;

   procedure Validate
     (File_Count      : U64;
      Inner_Count     : U64;
      Sections        : All_Sections;
      Section_Count   : U64;
      Opaques         : All_Opaques;
      Opaque_Count    : U64;
      Deviations      : All_Deviations;
      Deviation_Count : U64;
      Heaps           : All_Heaps;
      Heap_Count      : U64;
      Records         : All_Records;
      Record_Count    : U64;
      Items           : All_Items;
      Item_Count      : U64;
      Type_Count      : U64;
      Link_List_Count : U64;
      Pool            : All_Bytes;
      Pool_Len        : U64;
      Order           : in out All_Words;
      Key             : in out All_Keys;
      Tag_Dup         : in out All_Bytes;
      Data_Seen       : in out All_Bytes;
      Name_Seen       : in out All_Bytes;
      Heap_Owned      : in out All_Bytes;
      Opaque_Owned    : in out All_Bytes;
      Dev_Dup         : in out All_Bytes;
      Stack           : in out All_Words;
      Refused         : out U32;
      Why             : out Refusal)
   is
      Is_Refused : Boolean;
      Widest     : U64;
   begin
      Refused := 1;
      Why := No_Refusal;
      if not (Counted (File_Count) and then Counted (Inner_Count) and then Counted (Section_Count)
              and then Counted (Opaque_Count) and then Counted (Deviation_Count) and then Counted (Heap_Count)
              and then Counted (Record_Count) and then Counted (Item_Count) and then Counted (Pool_Len)
              and then Counted (Type_Count) and then Counted (Link_List_Count))
      then
         return;
      end if;
      Widest := Larger (Section_Count, Deviation_Count);
      Lw.Validate.Check
        (Big (File_Count),
         Big (Inner_Count),
         Sections (0 .. Last_Of (Section_Count)),
         Opaques (0 .. Last_Of (Opaque_Count)),
         Deviations (0 .. Last_Of (Deviation_Count)),
         Heaps (0 .. Last_Of (Heap_Count)),
         Records (0 .. Last_Of (Record_Count)),
         Items (0 .. Last_Of (Item_Count)),
         Big (Type_Count),
         Big (Link_List_Count),
         Pool (0 .. Last_Of (Pool_Len)),
         Order (0 .. Last_Of (Widest)),
         Key (0 .. Last_Of (Widest)),
         Tag_Dup (0 .. Last_Of (Section_Count)),
         Data_Seen (0 .. Last_Of (Section_Count)),
         Name_Seen (0 .. Last_Of (Section_Count)),
         Heap_Owned (0 .. Last_Of (Heap_Count)),
         Opaque_Owned (0 .. Last_Of (Opaque_Count)),
         Dev_Dup (0 .. Last_Of (Deviation_Count)),
         Stack (0 .. Last_Of (Record_Count)),
         Is_Refused,
         Why);
      Refused := (if Is_Refused then 1 else 0);
   end Validate;

   procedure Validate_Typed
     (Sections         : All_Sections;
      Section_Count    : U64;
      Deviations       : All_Deviations;
      Deviation_Count  : U64;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Word_Rows        : All_Word_Rows;
      Word_Count       : U64;
      Text_Rows        : All_Text_Rows;
      Text_Count       : U64;
      Pools            : All_Pools;
      Pool_Count       : U64;
      Maps             : All_Maps;
      Map_Count        : U64;
      Entries          : All_Entries;
      Entry_Count      : U64;
      Heap_Types       : All_Heap_Types;
      Heap_Types_Count : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Store            : All_Bytes;
      Store_Len        : U64;
      Where            : All_Words;
      Owned            : in out All_Bytes;
      Type_Dev         : in out All_Words;
      Earlier          : U32;
      Earlier_Why      : Refusal;
      Refused          : out U32;
      Why              : out Refusal)
   is
      Is_Refused : Boolean;
      Lay        : Lw.Store.Region_Map;
      Fine       : Boolean;
   begin
      Refused := 1;
      Why := No_Refusal;
      if not (Counted (Section_Count) and then Counted (Deviation_Count) and then Counted (Type_Count)
              and then Counted (Word_Count) and then Counted (Text_Count) and then Counted (Pool_Count)
              and then Counted (Map_Count) and then Counted (Entry_Count) and then Counted (Heap_Types_Count)
              and then Counted (Pool_Len) and then Pool_Count + Map_Count + Heap_Types_Count <= U32_Last)
      then
         return;
      end if;
      Layout_Of (Where, Store_Len, Lay, Fine);
      if not Fine then
         return;
      end if;
      Lw.Edit_Order.Check
        (Sections (0 .. Last_Of (Section_Count)),
         Deviations (0 .. Last_Of (Deviation_Count)),
         Type_Rows (0 .. Last_Of (Type_Count)),
         Word_Rows (0 .. Last_Of (Word_Count)),
         Text_Rows (0 .. Last_Of (Text_Count)),
         Pools (0 .. Last_Of (Pool_Count)),
         Maps (0 .. Last_Of (Map_Count)),
         Entries (0 .. Last_Of (Entry_Count)),
         Heap_Types (0 .. Last_Of (Heap_Types_Count)),
         Pool (0 .. Last_Of (Pool_Len)),
         Store (0 .. Last_Of (Store_Len)),
         Lay,
         Owned (0 .. Last_Of (Pool_Count + Map_Count + Heap_Types_Count)),
         Type_Dev (0 .. Last_Of (Type_Count)),
         Earlier /= 0,
         Earlier_Why,
         Is_Refused,
         Why);
      Refused := (if Is_Refused then 1 else 0);
   end Validate_Typed;

   procedure Typed_Body
     (Section          : Section_Row;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Word_Rows        : All_Word_Rows;
      Word_Count       : U64;
      Text_Rows        : All_Text_Rows;
      Text_Count       : U64;
      Pools            : All_Pools;
      Pool_Count       : U64;
      Maps             : All_Maps;
      Map_Count        : U64;
      Entries          : All_Entries;
      Entry_Count      : U64;
      Heap_Types       : All_Heap_Types;
      Heap_Types_Count : U64;
      Type_Dev         : in out All_Words;
      Deviations       : All_Deviations;
      Deviation_Count  : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Store            : All_Bytes;
      Store_Len        : U64;
      Where            : All_Words;
      Target           : in out All_Bytes;
      Target_Cap       : U64;
      Total            : out U64;
      State            : out U32)
   is
      Encoder  : Lw.Type_Write.Sink;
      Lay      : Lw.Store.Region_Map;
      Fine     : Boolean;
      No_Marks : Extent_Table (0 .. 0) := [(Table => 0, Field => No_Field, Row => 0, Start => 0, Len => 0)];
      Row      : Big;
   begin
      Total := 0;
      State := Emit_Code (Lw.Emit.Invalid);
      if not (Counted (Type_Count) and then Counted (Word_Count) and then Counted (Text_Count)
              and then Counted (Pool_Count) and then Counted (Map_Count) and then Counted (Entry_Count)
              and then Counted (Heap_Types_Count) and then Counted (Deviation_Count) and then Counted (Pool_Len)
              and then Counted (Target_Cap))
      then
         return;
      end if;
      for T in 0 .. Big (Type_Count) - 1 loop
         Type_Dev (T) := None;
      end loop;
      for D in 0 .. Big (Deviation_Count) - 1 loop
         Row := Big (Deviations (D).Row);
         if Deviations (D).Rule = Code (Type_Length) and then Row < Big (Type_Count) then
            Type_Dev (Row) := U32 (D);
         end if;
      end loop;
      Encoder := (Pos => 0, Ok => True, Writing => Target_Cap > 0, Recording => False, Mark_Count => 0);
      if Lw.Store.Is_Stored_Head (Section.Body_Table) then
         Layout_Of (Where, Store_Len, Lay, Fine);
         if not Fine then
            return;
         end if;
         Lw.Declared.Encode_Body
           (Section,
            Pool (0 .. Last_Of (Pool_Len)),
            Word_Rows (0 .. Last_Of (Word_Count)),
            Text_Rows (0 .. Last_Of (Text_Count)),
            Store (0 .. Last_Of (Store_Len)),
            Lay,
            Type_Rows (0 .. Last_Of (Type_Count)),
            Deviations (0 .. Last_Of (Deviation_Count)),
            Type_Dev (0 .. Last_Of (Type_Count)),
            Pools (0 .. Last_Of (Pool_Count)),
            0,
            Target (0 .. Last_Of (Target_Cap)),
            No_Marks,
            Encoder);
      else
      Lw.Typed.Encode_Section
        (Section,
         Type_Rows (0 .. Last_Of (Type_Count)),
         Word_Rows (0 .. Last_Of (Word_Count)),
         Text_Rows (0 .. Last_Of (Text_Count)),
         Pool (0 .. Last_Of (Pool_Len)),
         Deviations (0 .. Last_Of (Deviation_Count)),
         Type_Dev (0 .. Last_Of (Type_Count)),
         Pools (0 .. Last_Of (Pool_Count)),
         Maps (0 .. Last_Of (Map_Count)),
         Entries (0 .. Last_Of (Entry_Count)),
         Heap_Types (0 .. Last_Of (Heap_Types_Count)),
         0,
         Target (0 .. Last_Of (Target_Cap)),
         No_Marks,
         Encoder);
      end if;
      if not Encoder.Ok or else Encoder.Pos > U32_Last or else No_Marks (0).Len /= 0 then
         return;
      end if;
      Total := U64 (Encoder.Pos);
      State := Emit_Code (if Encoder.Pos > Big (Target_Cap) then Lw.Emit.Too_Small else Lw.Emit.Ok);
   end Typed_Body;

   procedure Room
     (Sections      : All_Sections;
      Section_Count : U64;
      Opaques       : All_Opaques;
      Opaque_Count  : U64;
      Need          : in out All_Words;
      Widest        : out U64)
   is
      Wanted : Lw.Declared.Need_Table;
      Width  : Big;
   begin
      Widest := 0;
      if not Counted (Section_Count) or else not Counted (Opaque_Count) then
         return;
      end if;
      Lw.Declared.Room (Sections (0 .. Last_Of (Section_Count)), Opaques (0 .. Last_Of (Opaque_Count)), Wanted, Width);
      for T in Wanted'Range loop
         Need (Big (Table_Id'Pos (T))) := U32 (Wanted (T));
      end loop;
      Widest := U64 (Width);
   end Room;

   procedure Declared_Extents
     (Sections         : All_Sections;
      Section_Count    : U64;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Word_Rows        : All_Word_Rows;
      Word_Count       : U64;
      Text_Rows        : All_Text_Rows;
      Text_Count       : U64;
      Pools            : All_Pools;
      Pool_Count       : U64;
      Type_Dev         : in out All_Words;
      Deviations       : All_Deviations;
      Deviation_Count  : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Store            : All_Bytes;
      Store_Len        : U64;
      Where            : All_Words;
      Sec_At           : in out All_Words;
      Marks            : in out All_Extents;
      Spare            : in out All_Extents;
      Mark_Cap         : U64;
      Mark_Count       : in out U64;
      State            : out U32)
   is
      Count : Big;
      Ok    : Boolean;
      Row   : Big;
      Lay   : Lw.Store.Region_Map;
      Fine  : Boolean;
   begin
      State := Emit_Code (Lw.Emit.Invalid);
      if not (Counted (Section_Count) and then Counted (Type_Count) and then Counted (Word_Count)
              and then Counted (Text_Count) and then Counted (Pool_Count) and then Counted (Deviation_Count)
              and then Counted (Pool_Len) and then Counted (Store_Len) and then Counted (Mark_Cap)
              and then Mark_Count <= Mark_Cap)
      then
         return;
      end if;
      Layout_Of (Where, Store_Len, Lay, Fine);
      if not Fine then
         return;
      end if;
      for T in 0 .. Big (Type_Count) - 1 loop
         Type_Dev (T) := None;
      end loop;
      for D in 0 .. Big (Deviation_Count) - 1 loop
         Row := Big (Deviations (D).Row);
         if Deviations (D).Rule = Code (Type_Length) and then Row < Big (Type_Count) then
            Type_Dev (Row) := U32 (D);
         end if;
      end loop;
      Count := Big (Mark_Count);
      Lw.Declared.Extents
        (Sections (0 .. Last_Of (Section_Count)),
         Pool (0 .. Last_Of (Pool_Len)),
         Word_Rows (0 .. Last_Of (Word_Count)),
         Text_Rows (0 .. Last_Of (Text_Count)),
         Store (0 .. Last_Of (Store_Len)),
         Lay,
         Type_Rows (0 .. Last_Of (Type_Count)),
         Deviations (0 .. Last_Of (Deviation_Count)),
         Type_Dev (0 .. Last_Of (Type_Count)),
         Pools (0 .. Last_Of (Pool_Count)),
         Sec_At (0 .. Last_Of (Section_Count)),
         Marks (0 .. Last_Of (Mark_Cap)),
         Count,
         Ok);
      if not Ok then
         return;
      end if;
      Lw.Mark_Sort.Sort (Marks (0 .. Last_Of (Mark_Cap)), Spare (0 .. Last_Of (Mark_Cap)), Count);
      Mark_Count := U64 (Count);
      State := Emit_Code (Lw.Emit.Ok);
   end Declared_Extents;

   procedure Catalogue_Counts (Counts : in out All_Words) is
   begin
      Lw.Catalogue.Counts (Counts);
   end Catalogue_Counts;

   procedure Catalogue
     (Tag                : out Catalogue_Data.Tag_Block;
      Class              : out Catalogue_Data.Class_Block;
      Attribute          : out Catalogue_Data.Attribute_Block;
      Type_Code          : out Catalogue_Data.Type_Code_Block;
      Link_Kind          : out Catalogue_Data.Link_Kind_Block;
      Refnum_Kind        : out Catalogue_Data.Refnum_Kind_Block;
      Measure_Flavour    : out Catalogue_Data.Measure_Flavour_Block;
      Primitive          : out Catalogue_Data.Primitive_Block;
      Primitive_Terminal : out Catalogue_Data.Primitive_Terminal_Block;
      Rule               : out Catalogue_Data.Rule_Block;
      Enum               : out Catalogue_Data.Enum_Block;
      Pool               : in out Catalogue_Data.Pool_Block)
   is
   begin
      Lw.Catalogue.Fill
        (Tag, Class, Attribute, Type_Code, Link_Kind, Refnum_Kind, Measure_Flavour, Primitive, Primitive_Terminal, Rule,
         Enum);
      Lw.Catalogue.Fill_Pool (Pool);
   end Catalogue;

   procedure Scratch_Sizes (Sizes : in out All_Words) is
   begin
      Derived_Calls.Scratch_Sizes (Sizes);
   end Scratch_Sizes;

   procedure Objects
     (Sections         : All_Sections;
      Section_Count    : U64;
      Heaps            : All_Heaps;
      Heap_Count       : U64;
      Records          : All_Records;
      Record_Count     : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Word_Rows        : All_Word_Rows;
      Word_Count       : U64;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Pools            : All_Pools;
      Pool_Count       : U64;
      Heap_Types       : All_Heap_Types;
      Heap_Types_Count : U64;
      Object_Rows      : in out Derived_Calls.All_Objects;
      Reference_Rows   : in out Derived_Calls.All_References;
      Work             : in out Derived_Calls.All_Work;
      Scopes           : in out Derived_Calls.All_Scopes;
      Key              : in out All_Keys;
      Order            : in out All_Words;
      Cap              : U64;
      Object_Count     : out U64;
      Reference_Count  : out U64;
      State            : out U32)
   is
   begin
      Derived_Calls.Objects
        (Sections, Section_Count, Heaps, Heap_Count, Records, Record_Count, Pool, Pool_Len, Word_Rows, Word_Count,
         Type_Rows, Type_Count, Pools, Pool_Count, Heap_Types, Heap_Types_Count, Object_Rows, Reference_Rows, Work,
         Scopes, Key, Order, Cap, Object_Count, Reference_Count, State);
   end Objects;

   procedure Text_Bound (Records : All_Records; Record_Count : U64; Bound : out U64) is
   begin
      Derived_Calls.Text_Bound (Records, Record_Count, Bound);
   end Text_Bound;

   procedure Texts
     (Sections          : All_Sections;
      Section_Count     : U64;
      Heaps             : All_Heaps;
      Heap_Count        : U64;
      Records           : All_Records;
      Record_Count      : U64;
      Pool              : All_Bytes;
      Pool_Len          : U64;
      Object_Rows       : Derived_Calls.All_Objects;
      Object_Count      : U64;
      Font_Tables       : Derived_Calls.All_Font_Tables;
      Font_Table_Count  : U64;
      Fonts             : Derived_Calls.All_Fonts;
      Font_Count        : U64;
      Work              : in out Derived_Calls.All_Text_Work;
      Found             : in out Derived_Calls.All_Found;
      Key               : in out All_Keys;
      Order             : in out All_Words;
      Found_Cap         : U64;
      Runs              : in out Derived_Calls.All_Runs;
      Scopes            : in out Derived_Calls.All_Text_Scopes;
      Run_Cap           : U64;
      Texts_Out         : in out Derived_Calls.All_Object_Texts;
      Labels_Out        : in out Derived_Calls.All_Labels;
      Runs_Out          : in out Derived_Calls.All_Text_Runs;
      Text_Count        : out U64;
      Label_Count       : out U64;
      Run_Count         : out U64;
      State             : out U32)
   is
   begin
      Derived_Calls.Texts
        (Sections, Section_Count, Heaps, Heap_Count, Records, Record_Count, Pool, Pool_Len, Object_Rows, Object_Count,
         Font_Tables, Font_Table_Count, Fonts, Font_Count, Work, Found, Key, Order, Found_Cap, Runs, Scopes, Run_Cap,
         Texts_Out, Labels_Out, Runs_Out, Text_Count, Label_Count, Run_Count, State);
   end Texts;

   procedure View_Bound
     (Type_Rows : All_Types; Type_Count : U64; Word_Rows : All_Word_Rows; Word_Count : U64; Bound : out U64)
   is
   begin
      Derived_Calls.View_Bound
        (Type_Rows, Type_Count, Word_Rows, Word_Count, Bound);
   end View_Bound;

   procedure Type_Views
     (Type_Rows    : All_Types;
      Type_Count   : U64;
      Word_Rows    : All_Word_Rows;
      Word_Count   : U64;
      Pools        : All_Pools;
      Pool_Count   : U64;
      Views        : in out Derived_Calls.All_Views;
      Members      : in out Derived_Calls.All_Members;
      Member_Cap   : U64;
      Member_Count : out U64;
      State        : out U32)
   is
   begin
      Derived_Calls.Type_Views
        (Type_Rows, Type_Count, Word_Rows, Word_Count, Pools, Pool_Count, Views, Members, Member_Cap,
         Member_Count, State);
   end Type_Views;

   procedure Link_Bound
     (Links      : Derived_Calls.All_Links;
      Link_Count : U64;
      Parts      : Derived_Calls.All_Link_Parts;
      Part_Count : U64;
      Paths      : out U64;
      Components : out U64)
   is
   begin
      Derived_Calls.Link_Bound
        (Links, Link_Count, Parts, Part_Count, Paths, Components);
   end Link_Bound;

   procedure Link_Rows
     (Links      : Derived_Calls.All_Links;
      Link_Count : U64;
      Parts      : Derived_Calls.All_Link_Parts;
      Part_Count : U64;
      Pool       : All_Bytes;
      Pool_Len   : U64;
      Names      : in out Derived_Calls.All_Link_Names;
      Paths      : in out Derived_Calls.All_Link_Paths;
      Path_Cap   : U64;
      Texts      : in out All_Text_Rows;
      Text_Cap   : U64;
      Path_Count : out U64;
      Text_Count : out U64;
      State      : out U32)
   is
   begin
      Derived_Calls.Link_Rows
        (Links, Link_Count, Parts, Part_Count, Pool, Pool_Len, Names, Paths, Path_Cap, Texts, Text_Cap,
         Path_Count, Text_Count, State);
   end Link_Rows;

   procedure Library_Bound
     (Sections      : All_Sections;
      Section_Count : U64;
      Blocks        : Derived_Calls.All_Blocks;
      Block_Count   : U64;
      Bound         : out U64)
   is
   begin
      Derived_Calls.Library_Bound
        (Sections, Section_Count, Blocks, Block_Count, Bound);
   end Library_Bound;

   procedure Summary
     (Sections         : All_Sections;
      Section_Count    : U64;
      Heaps            : All_Heaps;
      Heap_Count       : U64;
      Records          : All_Records;
      Record_Count     : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Text_Rows        : All_Text_Rows;
      Text_Count       : U64;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Versions         : Derived_Calls.All_Versions;
      Version_Count    : U64;
      Font_Tables      : Derived_Calls.All_Font_Tables;
      Font_Table_Count : U64;
      Fonts            : Derived_Calls.All_Fonts;
      Font_Count       : U64;
      Blocks           : Derived_Calls.All_Blocks;
      Block_Count      : U64;
      Link_Lists       : Derived_Calls.All_Link_Lists;
      Link_List_Count  : U64;
      Object_Rows      : Derived_Calls.All_Objects;
      Object_Count     : U64;
      Link_Texts       : All_Text_Rows;
      Link_Text_Count  : U64;
      Summary_Out      : out Derived_Calls.One_Summary;
      Texts_Out        : in out All_Text_Rows;
      Text_Cap         : U64;
      Text_Made        : out U64;
      State            : out U32)
   is
   begin
      Derived_Calls.Summary
        (Sections, Section_Count, Heaps, Heap_Count, Records, Record_Count, Pool, Pool_Len, Text_Rows,
         Text_Count, Type_Rows, Type_Count, Versions, Version_Count, Font_Tables, Font_Table_Count, Fonts,
         Font_Count, Blocks, Block_Count, Link_Lists, Link_List_Count, Object_Rows, Object_Count,
         Link_Texts, Link_Text_Count, Summary_Out, Texts_Out, Text_Cap, Text_Made, State);
   end Summary;

   procedure Graph_Scratch_Sizes (Sizes : in out All_Words) is
   begin
      Graph_Calls.Scratch_Sizes (Sizes);
   end Graph_Scratch_Sizes;

   procedure Structures
     (Counts     : Graph_Calls.Count_Slots;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : Derived_Calls.All_Objects;
      References : Derived_Calls.All_References;
      Facts      : in out Graph_Calls.All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out Graph_Calls.All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Frame_List : in out All_Words;
      Sel        : in out Graph_Calls.All_Selectors;
      Strings    : in out Graph_Calls.All_Pool_Strings;
      Frame_Of   : in out All_Words;
      Structs    : in out Graph_Calls.All_Structures;
      Frames     : in out Graph_Calls.All_Frames;
      Ranges     : in out Graph_Calls.All_Ranges;
      Made       : in out Graph_Calls.Count_Slots;
      State      : out U32)
   is
   begin
      Graph_Calls.Structures
        (Counts, Sections, Heaps, Records, Pool, Objects, References, Facts, Ref_Rows, Scopes, Key, Order,
         Frame_List, Sel, Strings, Frame_Of, Structs, Frames, Ranges, Made, State);
   end Structures;

   procedure Constants
     (Counts     : Graph_Calls.Count_Slots;
      Caps       : Graph_Calls.Count_Slots;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : Derived_Calls.All_Objects;
      References : Derived_Calls.All_References;
      Type_Rows  : All_Types;
      Word_Rows  : All_Word_Rows;
      Pools      : All_Pools;
      Facts      : in out Graph_Calls.All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out Graph_Calls.All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Controls   : in out Graph_Calls.All_Controls;
      Items      : in out All_Text_Rows;
      Typed      : in out All_Words;
      Elements   : in out Graph_Calls.All_Constants;
      Dims       : in out All_Word_Rows;
      Parts      : in out All_Text_Rows;
      Rows       : in out Graph_Calls.All_Constants;
      Dims_Out   : in out All_Word_Rows;
      Parts_Out  : in out All_Text_Rows;
      Prefix     : All_Text_Rows;
      Texts_Out  : in out All_Text_Rows;
      Paths_Of   : in out Graph_Calls.All_Node_Paths;
      Made       : in out Graph_Calls.Count_Slots;
      State      : out U32)
   is
   begin
      Graph_Calls.Constants
        (Counts, Caps, Sections, Heaps, Records, Pool, Objects, References, Type_Rows, Word_Rows, Pools, Facts, Ref_Rows,
         Scopes, Key, Order, Controls, Items, Typed, Elements, Dims, Parts, Rows, Dims_Out, Parts_Out, Prefix, Texts_Out,
         Paths_Of, Made, State);
   end Constants;

   procedure First_Constant_Caps (Derived_Texts : U64; Caps : out Graph_Calls.Count_Slots) is
   begin
      Lw.Constant_Caps.First_Caps (Derived_Texts, Caps);
   end First_Constant_Caps;

   procedure Grow_Constant_Caps (Derived_Texts : U64; Caps : in out Graph_Calls.Count_Slots; Ok : out U32) is
      Grown : Boolean;
   begin
      Lw.Constant_Caps.Grow_Caps (Derived_Texts, Caps, Grown);
      Ok := (if Grown then 1 else 0);
   end Grow_Constant_Caps;

   procedure First_Graph_Caps (Objects : U64; Cap : out Diagram_Calls.Caps) is
   begin
      Diagram_Calls.First_Caps (Objects, Cap);
   end First_Graph_Caps;

   procedure Grow_Graph_Caps (Cap : in out Diagram_Calls.Caps; Ok : out U32) is
      Grown : Boolean;
   begin
      Diagram_Calls.Grow_Caps (Cap, Grown);
      Ok := (if Grown then 1 else 0);
   end Grow_Graph_Caps;

   procedure Diagram_Scratch_Sizes (Sizes : in out All_Words) is
   begin
      Diagram_Calls.Scratch_Sizes (Sizes);
   end Diagram_Scratch_Sizes;

   procedure Graph
     (Counts     : Graph_Calls.Count_Slots;
      Cap        : Diagram_Calls.Caps;
      Sections   : All_Sections;
      Heaps      : All_Heaps;
      Records    : All_Records;
      Pool       : All_Bytes;
      Objects    : Derived_Calls.All_Objects;
      References : Derived_Calls.All_References;
      Type_Rows  : All_Types;
      Word_Rows  : All_Word_Rows;
      Pools      : All_Pools;
      Versions   : Derived_Calls.All_Versions;
      Images     : Diagram_Calls.All_Images;
      Link_Lists : Derived_Calls.All_Link_Lists;
      Links      : Derived_Calls.All_Links;
      Link_Parts : Derived_Calls.All_Link_Parts;
      Texts      : All_Text_Rows;
      Type_Refs  : Diagram_Calls.All_Type_Refs;
      Blocks     : Diagram_Calls.All_Number_Blocks;
      Structs    : Graph_Calls.All_Structures;
      Frames     : Graph_Calls.All_Frames;
      Paths_Of   : Graph_Calls.All_Node_Paths;
      Facts      : in out Graph_Calls.All_Facts;
      Ref_Rows   : in out All_Words;
      Scopes     : in out Graph_Calls.All_Graph_Scopes;
      Key        : in out All_Keys;
      Order      : in out All_Words;
      Attach_Of  : in out All_Words;
      Dco_Of     : in out All_Words;
      Slots      : in out Diagram_Calls.All_Slots;
      List_A     : in out All_Words;
      List_B     : in out All_Words;
      Pend       : in out Diagram_Calls.All_Pending;
      Pairs      : in out Diagram_Calls.All_Pairs;
      Node_Rows  : in out Diagram_Calls.All_Nodes;
      Terms      : in out Diagram_Calls.All_Terminals;
      Wires      : in out Diagram_Calls.All_Wires;
      Ends       : in out Diagram_Calls.All_Wire_Ends;
      Paths      : in out Diagram_Calls.All_Paths;
      Path_Nodes : in out Diagram_Calls.All_Path_Nodes;
      Wire_Of    : in out All_Words;
      Hidden     : in out Diagram_Calls.All_Flags;
      Sums       : in out Diagram_Calls.All_Sums;
      Visible    : in out Diagram_Calls.All_Flags;
      Drawn      : in out Diagram_Calls.All_Flags;
      Parent     : in out All_Words;
      Table      : in out Diagram_Calls.All_Meetings;
      Cover_L    : in out Diagram_Calls.All_Heap_Items;
      Icon_L     : in out Diagram_Calls.All_Heap_Items;
      Furn_L     : in out Diagram_Calls.All_Heap_Items;
      Shell_L    : in out Diagram_Calls.All_Heap_Items;
      Segs       : in out Diagram_Calls.All_Segments;
      Controls   : in out Graph_Calls.All_Controls;
      Items      : in out All_Text_Rows;
      Typed      : in out All_Words;
      Data_Items : in out All_Words;
      Bound      : in out All_Words;
      Pane_Slots : in out Diagram_Calls.All_Pane_Slots;
      Draw_Slots : in out Diagram_Calls.All_Draw_Slots;
      Sort_Key   : in out All_Keys;
      Draws      : in out Diagram_Calls.All_Draws;
      Made       : in out Graph_Calls.Count_Slots;
      State      : out U32)
   is
   begin
      Diagram_Calls.Graph
        (Counts, Cap, Sections, Heaps, Records, Pool, Objects, References, Type_Rows, Word_Rows, Pools, Versions, Images,
         Link_Lists, Links, Link_Parts, Texts, Type_Refs, Blocks, Structs, Frames, Paths_Of, Facts, Ref_Rows, Scopes,
         Key, Order, Attach_Of, Dco_Of, Slots, List_A, List_B, Pend, Pairs, Node_Rows, Terms, Wires, Ends, Paths,
         Path_Nodes, Wire_Of, Hidden, Sums, Visible, Drawn, Parent, Table, Cover_L, Icon_L, Furn_L, Shell_L, Segs,
         Controls, Items, Typed, Data_Items, Bound, Pane_Slots, Draw_Slots, Sort_Key, Draws, Made, State);
   end Graph;

   procedure Utf8_Spans
     (Spans    : in out Text_Calls.All_Spans;
      Count    : U64;
      Pool     : All_Bytes;
      Pool_Len : U64;
      Keys     : in out All_Keys;
      Order    : in out All_Words;
      Kept     : out U64;
      Bound    : out U64)
   is
   begin
      Text_Calls.Utf8_Spans (Spans, Count, Pool, Pool_Len, Keys, Order, Kept, Bound);
   end Utf8_Spans;

   procedure Utf8_Texts
     (Spans     : Text_Calls.All_Spans;
      Kept      : U64;
      Pool      : All_Bytes;
      Pool_Len  : U64;
      Encoding  : U32;
      Rows      : in out Text_Calls.All_Utf8_Texts;
      Extra     : in out All_Bytes;
      Extra_Cap : U64;
      Extra_Len : out U64;
      State     : out U32)
   is
   begin
      Text_Calls.Utf8_Texts (Spans, Kept, Pool, Pool_Len, Encoding, Rows, Extra, Extra_Cap, Extra_Len, State);
   end Utf8_Texts;

   procedure Coverage
     (Sections         : All_Sections;
      Section_Count    : U64;
      Deviations       : All_Deviations;
      Deviation_Count  : U64;
      Heaps            : All_Heaps;
      Heap_Count       : U64;
      Records          : All_Records;
      Record_Count     : U64;
      Items            : All_Items;
      Item_Count       : U64;
      Opaques          : All_Opaques;
      Opaque_Count     : U64;
      Type_Rows        : All_Types;
      Type_Count       : U64;
      Word_Rows        : All_Word_Rows;
      Word_Count       : U64;
      Text_Rows        : All_Text_Rows;
      Text_Count       : U64;
      Pools            : All_Pools;
      Pool_Count       : U64;
      Maps             : All_Maps;
      Map_Count        : U64;
      Entry_Rows       : All_Entries;
      Entry_Count      : U64;
      Heap_Types       : All_Heap_Types;
      Heap_Types_Count : U64;
      Pool             : All_Bytes;
      Pool_Len         : U64;
      Store            : All_Bytes;
      Store_Len        : U64;
      Where            : All_Words;
      Ext_Len          : All_Words;
      Inner            : All_Keys;
      Type_Dev         : in out All_Words;
      Heap_Dev         : in out All_Words;
      Payloads         : in out All_Words;
      Rows             : in out Text_Calls.All_Coverage;
      State            : out U32)
   is
   begin
      Text_Calls.Coverage
        (Sections, Section_Count, Deviations, Deviation_Count, Heaps, Heap_Count, Records, Record_Count, Items,
         Item_Count, Opaques, Opaque_Count, Type_Rows, Type_Count, Word_Rows, Word_Count, Text_Rows, Text_Count, Pools,
         Pool_Count, Maps, Map_Count, Entry_Rows, Entry_Count, Heap_Types, Heap_Types_Count, Pool, Pool_Len, Store,
         Store_Len, Where, Ext_Len, Inner, Type_Dev, Heap_Dev, Payloads, Rows, State);
   end Coverage;

end Lw.Exports;
