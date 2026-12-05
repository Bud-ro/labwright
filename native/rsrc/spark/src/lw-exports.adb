with Lw.Build;
with Lw.Container;
with Lw.Container_Read;
with Lw.Envelope;
with Lw.Heap_Frame;
with Lw.Png;
with Lw.Emit;
with Lw.Validate;
with Lw.Typed_Validate;
with Lw.Type_Write;
with Lw.Declared;
with Lw.Sorting;
with Lw.Store;

package body Lw.Exports is

   use type Build.Status;
   use type Lw.Emit.Status;

   function Build_Code (S : Build.Status) return U32 is (U32 (Build.Status'Pos (S)));

   function Emit_Code (S : Lw.Emit.Status) return U32 is (U32 (Lw.Emit.Status'Pos (S)));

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
      Result : Build.Status := Build.Ok;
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
      Counts := (Type_Count => Length (Type_Count), Word_Count => Length (Word_Count),
                 Text_Count => Length (Text_Count), Deviation_Count => Length (Deviation_Count), Pending_Count => 0);
      Typed := (Pools => Length (Pool_Count), Maps => Length (Map_Count), Entries => Length (Entry_Count),
                Heap_Types => Length (Heap_Types_Count), Faults => Length (Fault_Count),
                Opaques => Length (Opaque_Count));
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
      if Result = Build.Ok then
         if not Counted (Store_Len) or else not Counted (Inner_Len)
           or else not Lw.Store.Laid_Out (Big (Store_Len), Where (0 .. Lw.Store.Where_Len - 1))
         then
            State := Build_Code (Build.No_Room);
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
            Faults (0 .. Last_Of (Fault_Cap)),
            Dropped (0 .. Last_Of (Opaque_Count)),
            Renumber (0 .. Last_Of (Opaque_Count)),
            Store (0 .. Last_Of (Store_Len)),
            Where (0 .. Lw.Store.Where_Len - 1),
            File_Kind,
            Inner (0 .. Last_Of (Inner_Len)),
            Version (0 .. Lw.Declared.Version_Words - 1),
            Counts,
            Typed,
            Result);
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
      Refused          : out U32;
      Why              : out Refusal)
   is
      Is_Refused : Boolean;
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
      Lw.Typed_Validate.Check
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
         Owned (0 .. Last_Of (Pool_Count + Map_Count + Heap_Types_Count)),
         Type_Dev (0 .. Last_Of (Type_Count)),
         Is_Refused,
         Why);
      if not Is_Refused then
         if not Counted (Store_Len) or else not Lw.Store.Laid_Out (Big (Store_Len), Where (0 .. Lw.Store.Where_Len - 1))
         then
            Why := No_Refusal;
            return;
         end if;
         Lw.Declared.Validate
           (Sections (0 .. Last_Of (Section_Count)),
            Pool (0 .. Last_Of (Pool_Len)),
            Word_Rows (0 .. Last_Of (Word_Count)),
            Text_Rows (0 .. Last_Of (Text_Count)),
            Store (0 .. Last_Of (Store_Len)),
            Where (0 .. Lw.Store.Where_Len - 1),
            Type_Rows (0 .. Last_Of (Type_Count)),
            Deviations (0 .. Last_Of (Deviation_Count)),
            Type_Dev (0 .. Last_Of (Type_Count)),
            Pools (0 .. Last_Of (Pool_Count)),
            Is_Refused,
            Why);
      end if;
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
         if not Counted (Store_Len) or else not Lw.Store.Laid_Out (Big (Store_Len), Where (0 .. Lw.Store.Where_Len - 1))
         then
            return;
         end if;
         Lw.Declared.Encode_Body
           (Section,
            Pool (0 .. Last_Of (Pool_Len)),
            Word_Rows (0 .. Last_Of (Word_Count)),
            Text_Rows (0 .. Last_Of (Text_Count)),
            Store (0 .. Last_Of (Store_Len)),
            Where (0 .. Lw.Store.Where_Len - 1),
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
      Mark_Cap         : U64;
      Mark_Count       : in out U64;
      State            : out U32)
   is
      Count : Big;
      Ok    : Boolean;
      Row   : Big;
   begin
      State := Emit_Code (Lw.Emit.Invalid);
      if not (Counted (Section_Count) and then Counted (Type_Count) and then Counted (Word_Count)
              and then Counted (Text_Count) and then Counted (Pool_Count) and then Counted (Deviation_Count)
              and then Counted (Pool_Len) and then Counted (Store_Len) and then Counted (Mark_Cap)
              and then Mark_Count <= Mark_Cap)
        or else not Lw.Store.Laid_Out (Big (Store_Len), Where (0 .. Lw.Store.Where_Len - 1))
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
      Count := Big (Mark_Count);
      Lw.Declared.Extents
        (Sections (0 .. Last_Of (Section_Count)),
         Pool (0 .. Last_Of (Pool_Len)),
         Word_Rows (0 .. Last_Of (Word_Count)),
         Text_Rows (0 .. Last_Of (Text_Count)),
         Store (0 .. Last_Of (Store_Len)),
         Where (0 .. Lw.Store.Where_Len - 1),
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
      Lw.Sorting.Sort_Extents (Marks (0 .. Last_Of (Mark_Cap)), Count);
      Mark_Count := U64 (Count);
      State := Emit_Code (Lw.Emit.Ok);
   end Declared_Extents;

end Lw.Exports;
