with Lw.Rules;      use Lw.Rules;
with Lw.Container;  use Lw.Container;
with Lw.Cursor;     use Lw.Cursor;
with Lw.Heap_Write;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Sorting;
with Lw.Type_Write; use Lw.Type_Write;
with Lw.Typed;
with Lw.Container_Layout;
with Lw.Container_Frames;  use Lw.Container_Frames;
with Lw.Container_Write;   use Lw.Container_Write;
with Lw.Document_Frames;   use Lw.Document_Frames;

package body Lw.Emit is

   No_Mark : constant Extent_Row := (Table => 0, Field => No_Field, Row => 0, Start => 0, Len => 0);

   type File_Field is (Kind_Field, Creator_Field, Format_Field);

   function Field_Of (F : File_Field) return U16 is (U16 (File_Field'Pos (F)));

   Format_Len : constant := 2;

   procedure Index_Body_Deviations
     (Deviations : Deviation_Array;
      Heaps      : Big;
      Types      : Big;
      Type_Dev   : in out U32_Array;
      Heap_Dev   : in out U32_Array;
      Ok         : out Boolean)
   with
     Pre  => Deviations'First = 0 and then Type_Dev'First = 0 and then Heap_Dev'First = 0
       and then Heaps in 0 .. Heap_Dev'Length and then Types in 0 .. Type_Dev'Length,
     Post => (if Ok then Heaps_Indexed (Deviations, Heap_Dev, Heaps))
   is
      Dev : Deviation_Row;
      Row : Big;
   begin
      Ok := True;
      for H in 0 .. Heaps - 1 loop
         Heap_Dev (H) := None;
         pragma Loop_Invariant (for all J in 0 .. H => Heap_Dev (J) = None);
      end loop;
      for T in 0 .. Types - 1 loop
         Type_Dev (T) := None;
      end loop;
      for D in Deviations'Range loop
         Dev := Deviations (D);
         Row := Big (Dev.Row);
         if Dev.Rule = Code (Heap_Length) then
            if Row >= Heaps then
               Ok := False;
               return;
            end if;
            Heap_Dev (Row) := U32 (D);
         elsif Dev.Rule = Code (Type_Length) and then Row < Types then
            Type_Dev (Row) := U32 (D);
         end if;
         pragma Loop_Invariant
           (for all H in 0 .. Heaps - 1 => Last_Match_Upto (Deviations, Heap_Length, H, Heap_Dev (H), D + 1));
      end loop;
   end Index_Body_Deviations;

   procedure Heap_Length_Of
     (Heap : Heap_Row; Records : Record_Array; Items : Item_Array; Len : out Big; Ok : out Boolean)
   with
     Pre => Records'First = 0 and then Items'First = 0,
     Post => (if Ok then Len in 0 .. 2 ** 40)
   is
   begin
      Heap_Write.Body_Len
        (Records, Big (Heap.Records_First), Big (Heap.Records_Count), Items, Big (Heap.Tail.Len), Len, Ok);
   end Heap_Length_Of;

   procedure Write_Heap
     (Heap       : Heap_Row;
      Length_Dev : U32;
      Records    : Record_Array;
      Items      : Item_Array;
      Deviations : Deviation_Array;
      Pool       : Byte_Array;
      Scopes     : in out U32_Array;
      Target     : in out Byte_Array;
      At_Offset  : Big;
      Len        : Big;
      Ok         : in out Boolean)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Deviations'First = 0 and then Pool'First = 0
       and then Scopes'First = 0 and then Target'First = 0 and then Fits (Target'Length, At_Offset, Len),
     Post => (if Ok then
                Heap_Image (Heap, Records, Items, Deviations, Pool, Length_Dev, Target, At_Offset, Len)
                and then Kept (Target'Old, Target, At_Offset, At_Offset + Len))
   is
      Done : Boolean;
   begin
      if not Ok then
         return;
      end if;
      Heap_Write.Write_Body
        (Records, Big (Heap.Records_First), Big (Heap.Records_Count), Items, Pool, Heap.Tail,
         Dev_Span (Deviations, Length_Dev), Length_Dev /= None, Scopes, Target, At_Offset, Len, Done);
      Ok := Done;
   end Write_Heap;

   procedure Heap_Body
     (Heap_Index : Big;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Deviations : Deviation_Array;
      Pool       : Byte_Array;
      Scopes     : in out U32_Array;
      Target     : in out Byte_Array;
      Total      : out Big;
      State      : out Status)
   is
      Length_Dev : U32 := None;
      Ok         : Boolean;
      Dev        : Deviation_Row;
   begin
      Total := 0;
      if Heap_Index >= Heaps'Length then
         State := Invalid;
         return;
      end if;
      for D in Deviations'Range loop
         Dev := Deviations (D);
         if Dev.Rule = Code (Heap_Length) and then Big (Dev.Row) = Heap_Index then
            Length_Dev := U32 (D);
         end if;
      end loop;
      Heap_Length_Of (Heaps (Heap_Index), Records, Items, Total, Ok);
      if not Ok then
         State := Invalid;
         return;
      end if;
      if Total > U32_Last then
         State := Too_Large;
         return;
      end if;
      if Total > Target'Length then
         State := Too_Small;
         return;
      end if;
      Write_Heap (Heaps (Heap_Index), Length_Dev, Records, Items, Deviations, Pool, Scopes, Target, 0, Total, Ok);
      State := (if Ok then Emit.Ok else Invalid);
   end Heap_Body;

   procedure Measure_Payloads
     (Sections   : Section_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Opaques    : Opaque_Array;
      Type_Rows  : Type_Array;
      Word_Rows  : Word_Array;
      Text_Rows  : Text_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entry_Rows : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Type_Dev   : U32_Array;
      Ext_Len    : U32_Array;
      Payloads   : in out U32_Array;
      State      : in out Status)
   with
     Pre => Sections'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Opaques'First = 0 and then Type_Rows'First = 0 and then Word_Rows'First = 0
       and then Text_Rows'First = 0 and then Pools'First = 0 and then Maps'First = 0 and then Entry_Rows'First = 0
       and then Heap_Types'First = 0 and then Pool'First = 0 and then Deviations'First = 0 and then Type_Dev'First = 0
       and then Ext_Len'First = 0 and then Payloads'First = 0 and then Sections'Length <= Ext_Len'Length
       and then Sections'Length <= Payloads'Length
   is
      S   : Section_Row;
      Len : Big;
      Ok  : Boolean;
   begin
      for R in Sections'Range loop
         S := Sections (R);
         if Ext_Len (R) /= None then
            Payloads (R) := Ext_Len (R);
         elsif S.Body_Table = Code (T_Heap) then
            if Big (S.Head) >= Heaps'Length then
               State := Invalid;
               return;
            end if;
            Heap_Length_Of (Heaps (Big (S.Head)), Records, Items, Len, Ok);
            if not Ok then
               State := Invalid;
               return;
            end if;
            if Len > U32_Last then
               State := Too_Large;
               return;
            end if;
            Payloads (R) := U32 (Len);
         elsif Is_Typed (S.Body_Table) then
            declare
               Encoder : Sink := (Pos => 0, Ok => True, Writing => False, Recording => False, Mark_Count => 0);
               No_Bytes : Byte_Array (0 .. 0) := [0];
               No_Marks : Extent_Array (0 .. 0) := [No_Mark];
            begin
               Typed.Encode_Section
                 (S, Type_Rows, Word_Rows, Text_Rows, Pool, Deviations, Type_Dev, Pools, Maps, Entry_Rows, Heap_Types, 0, No_Bytes,
                  No_Marks, Encoder);
               if not Encoder.Ok or else Encoder.Pos > U32_Last or else No_Bytes (0) /= 0
                 or else No_Marks (0).Len /= 0
               then
                  State := Invalid;
                  return;
               end if;
               Payloads (R) := U32 (Encoder.Pos);
            end;
         else
            if Big (S.Head) >= Opaques'Length then
               State := Invalid;
               return;
            end if;
            Payloads (R) := Opaques (Big (S.Head)).Content.Len;
         end if;
      end loop;
   end Measure_Payloads;

   procedure Write_Section
     (Sections   : Section_Array;
      Deviations : Deviation_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Opaques    : Opaque_Array;
      Pool       : Byte_Array;
      Ext        : Byte_Array;
      Ext_At     : U32_Array;
      Ext_Len    : U32_Array;
      Gap_Dev    : U32_Array;
      Heap_Dev   : U32_Array;
      Sec_Rels   : U32_Array;
      Payloads   : U32_Array;
      R          : Big;
      Scopes     : in out U32_Array;
      B          : in out Byte_Array;
      Pos        : in out Big;
      Ok         : in out Boolean)
   with
     Pre  => Sections'First = 0 and then Deviations'First = 0 and then Heaps'First = 0 and then Records'First = 0
       and then Items'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Gap_Dev'First = 0 and then Heap_Dev'First = 0
       and then Sec_Rels'First = 0 and then Payloads'First = 0 and then Scopes'First = 0 and then B'First = 0
       and then R in Sections'Range and then R < Ext_At'Length and then R < Ext_Len'Length and then R < Gap_Dev'Length
       and then R < Sec_Rels'Length and then R < Payloads'Length and then Pos = Start_Of (Sec_Rels, R),
     Post => Pos >= 0
       and then (if Ok then
                   Pos = Section_End (Deviations, Gap_Dev, Sec_Rels, Payloads, R) and then Pos <= B'Length
                   and then Below (B'Old, B, Pos'Old)
                   and then Section_Image (Deviations, Pool, Gap_Dev, Sec_Rels, Payloads, R, B)
                   and then Body_Image
                              (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len,
                               Heap_Dev, Sec_Rels, Payloads, R, B))
   is
      S        : constant Section_Row := Sections (R);
      Head     : constant Big := Big (S.Head);
      Len      : constant Big := Big (Payloads (R));
      Start    : constant Big := Pos with Ghost;
      Original : constant Byte_Array := B with Ghost;
      Worded   : Byte_Array (B'Range) with Ghost;
      Filled   : Byte_Array (B'Range) with Ghost;
   begin
      Put32 (B, Pos, B'Length, Payloads (R), Ok);
      if not Ok then
         return;
      end if;
      Worded := B;
      if Ext_Len (R) /= None then
         if Payloads (R) /= Ext_Len (R) then
            Ok := False;
            return;
         end if;
         Put_Bytes (B, Pos, B'Length, Ext, Big (Ext_At (R)), Len, Ok);
         pragma Assert
           (if Ok then
              Body_Image
                (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Sec_Rels,
                 Payloads, R, B));
      elsif S.Body_Table = Code (T_Heap) then
         if Head < Heaps'Length and then Head < Heap_Dev'Length and then Fits (B'Length, Pos, Len) then
            Write_Heap (Heaps (Head), Heap_Dev (Head), Records, Items, Deviations, Pool, Scopes, B, Pos, Len, Ok);
            pragma Assert
              (if Ok then
                 Body_Image
                   (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev,
                    Sec_Rels, Payloads, R, B));
            Pos := Pos + Len;
         else
            Ok := False;
         end if;
      elsif Is_Typed (S.Body_Table) then
         if Fits (B'Length, Pos, Len) then
            Pos := Pos + Len;
         else
            Ok := False;
         end if;
      elsif Head < Opaques'Length and then Payloads (R) = Opaques (Head).Content.Len then
         Put_Bytes (B, Pos, B'Length, Pool, Big (Opaques (Head).Content.First), Len, Ok);
         pragma Assert
           (if Ok then
              Body_Image
                (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Sec_Rels,
                 Payloads, R, B));
      else
         Ok := False;
      end if;
      if not Ok then
         return;
      end if;
      pragma Assert (Pos = End_Of (Sec_Rels, Payloads, R));
      pragma Assert (Kept (Worded, B, Start + Word, Pos));
      Kept_Below (Worded, B, Start + Word, Pos);
      Word_Below (Worded, B, Start, Payloads (R), Start + Word);
      pragma Assert
        (Body_Image
           (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Sec_Rels,
            Payloads, R, B));
      Filled := B;
      if Gap_Dev (R) /= None then
         Put_Dev (B, Pos, Deviations, Pool, Gap_Dev (R), Ok);
      else
         Put_Zeros (B, Pos, B'Length, Pad_Len (Pos), Ok);
      end if;
      if not Ok then
         return;
      end if;
      Kept_Below (Filled, B, End_Of (Sec_Rels, Payloads, R), Pos);
      Word_Below (Filled, B, Start, Payloads (R), End_Of (Sec_Rels, Payloads, R));
      Body_Below
        (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Sec_Rels, Payloads,
         R, End_Of (Sec_Rels, Payloads, R), Filled, B);
      Kept_Below (Original, Worded, Start, Start + Word);
      Below_Join (Original, Worded, Filled, Start, Start + Word);
      Below_Join (Original, Filled, B, Start, End_Of (Sec_Rels, Payloads, R));
   end Write_Section;

   procedure Write_Data
     (Sections   : Section_Array;
      Deviations : Deviation_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Opaques    : Opaque_Array;
      Pool       : Byte_Array;
      Ext        : Byte_Array;
      Ext_At     : U32_Array;
      Ext_Len    : U32_Array;
      Order      : U32_Array;
      Gap_Dev    : U32_Array;
      Heap_Dev   : U32_Array;
      Sec_Rels   : U32_Array;
      Payloads   : U32_Array;
      Lead       : Big;
      Info       : Big;
      Scopes     : in out U32_Array;
      B          : in out Byte_Array;
      Pos        : in out Big;
      Ok         : in out Boolean)
   with
     Pre  => Sections'First = 0 and then Deviations'First = 0 and then Heaps'First = 0 and then Records'First = 0
       and then Items'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Order'First = 0 and then Gap_Dev'First = 0
       and then Heap_Dev'First = 0 and then Sec_Rels'First = 0 and then Payloads'First = 0 and then Scopes'First = 0
       and then B'First = 0 and then Data_Ready (Sections, Order, Gap_Dev, Sec_Rels, Payloads)
       and then Lead in 0 .. U32_Last
       and then Data_Chain (Sections, Deviations, Order, Gap_Dev, Sec_Rels, Payloads, Lead, Info)
       and then Sections'Length <= Ext_At'Length and then Sections'Length <= Ext_Len'Length
       and then Pos = Data_Offset + Lead and then Pos <= B'Length,
     Post => Pos >= 0
       and then (if Ok then
                   Pos = Info and then Pos <= B'Length and then Below (B'Old, B, Pos'Old)
                   and then Data_Upto (Sections, Deviations, Pool, Order, Gap_Dev, Sec_Rels, Payloads, Sections'Length,
                                       Info, B)
                   and then Bodies_Upto
                              (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len,
                               Heap_Dev, Order, Gap_Dev, Sec_Rels, Payloads, Sections'Length, Info, B))
   is
      N       : constant Big := Sections'Length;
      R       : Big;
      Start   : Big with Ghost;
      Before  : Byte_Array (B'Range) with Ghost;
      Entered : constant Byte_Array := B with Ghost;
   begin
      if not Ok then
         return;
      end if;
      for K in 0 .. N - 1 loop
         R := Big (Order (K));
         pragma Assert (if K = 0 then Big (Sec_Rels (R)) = Lead);
         pragma Assert (Pos = Start_Of (Sec_Rels, R));
         Start := Pos;
         Before := B;
         Write_Section
           (Sections, Deviations, Heaps, Records, Items, Opaques, Pool, Ext, Ext_At, Ext_Len, Gap_Dev, Heap_Dev,
            Sec_Rels, Payloads, R, Scopes, B, Pos, Ok);
         exit when not Ok;
         pragma Assert (Pos = Section_End (Deviations, Gap_Dev, Sec_Rels, Payloads, R));
         pragma Assert (Start <= End_Of (Sec_Rels, Payloads, R));
         pragma Assert (Start <= Pos);
         Data_Below (Sections, Deviations, Pool, Order, Gap_Dev, Sec_Rels, Payloads, K, Start, Before, B);
         Data_Snoc (Sections, Deviations, Pool, Order, Gap_Dev, Sec_Rels, Payloads, K, Start, Pos, B);
         Bodies_Below
           (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap_Dev,
            Sec_Rels, Payloads, K, Start, Before, B);
         Bodies_Snoc
           (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap_Dev,
            Sec_Rels, Payloads, K, Start, Pos, B);
         Below_Join (Entered, Before, B, Data_Offset + Lead, Start);
         pragma Loop_Invariant
           (Ok and then Pos = Section_End (Deviations, Gap_Dev, Sec_Rels, Payloads, Big (Order (K)))
            and then Pos <= B'Length);
         pragma Loop_Invariant (Below (Entered, B, Data_Offset + Lead));
         pragma Loop_Invariant
           (Data_Upto (Sections, Deviations, Pool, Order, Gap_Dev, Sec_Rels, Payloads, K + 1, Pos, B));
         pragma Loop_Invariant
           (Bodies_Upto
              (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order,
               Gap_Dev, Sec_Rels, Payloads, K + 1, Pos, B));
      end loop;
      if Ok and then N > 0 then
         pragma Assert (Next_Of (Sections, Order, Sec_Rels, Info, N - 1) = Info);
      end if;
   end Write_Data;

   procedure Write_Typed
     (Sections   : Section_Array;
      Type_Rows  : Type_Array;
      Word_Rows  : Word_Array;
      Text_Rows  : Text_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entry_Rows : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Type_Dev   : U32_Array;
      Pool       : Byte_Array;
      Deviations : Deviation_Array;
      Ext_Len    : U32_Array;
      Sec_Rels   : U32_Array;
      Payloads   : U32_Array;
      B          : in out Byte_Array;
      Ok         : out Boolean)
   with
     Pre => Sections'First = 0 and then Type_Rows'First = 0 and then Word_Rows'First = 0 and then Text_Rows'First = 0
       and then Pools'First = 0 and then Maps'First = 0 and then Entry_Rows'First = 0 and then Heap_Types'First = 0
       and then Type_Dev'First = 0 and then Pool'First = 0 and then Deviations'First = 0 and then Ext_Len'First = 0
       and then Sec_Rels'First = 0 and then Payloads'First = 0 and then Sections'Length <= Ext_Len'Length
       and then Sections'Length <= Sec_Rels'Length
       and then Sections'Length <= Payloads'Length
   is
      At_Body : Big;
   begin
      Ok := True;
      for R in Sections'Range loop
         if Ext_Len (R) = None and then Is_Typed (Sections (R).Body_Table) then
            At_Body := Slot (Sec_Rels, R);
            declare
               Encoder  : Sink := (Pos => At_Body, Ok => True, Writing => True, Recording => False, Mark_Count => 0);
               No_Marks : Extent_Array (0 .. 0) := [No_Mark];
            begin
               Typed.Encode_Section
                 (Sections (R), Type_Rows, Word_Rows, Text_Rows, Pool, Deviations, Type_Dev, Pools, Maps, Entry_Rows,
                  Heap_Types, 0, B, No_Marks, Encoder);
               if not Encoder.Ok or else Encoder.Pos /= At_Body + Big (Payloads (R)) or else No_Marks (0).Len /= 0 then
                  Ok := False;
                  return;
               end if;
            end;
         end if;
      end loop;
   end Write_Typed;

   procedure Write_Image
     (File       : Rows.File_Row;
      Sections   : Section_Array;
      Deviations : Deviation_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Opaques    : Opaque_Array;
      Pool       : Byte_Array;
      Ext        : Byte_Array;
      Ext_At     : U32_Array;
      Ext_Len    : U32_Array;
      Files      : File_Devs;
      Gap_Dev    : U32_Array;
      Word8_Dev  : U32_Array;
      Word16_Dev : U32_Array;
      Order      : U32_Array;
      By_Name    : U32_Array;
      Firsts     : U32_Array;
      Sec_Rels   : U32_Array;
      Payloads   : U32_Array;
      Names      : U32_Array;
      Heap_Dev   : U32_Array;
      Shape      : Frame;
      Scopes     : in out U32_Array;
      B          : in out Byte_Array;
      Ok         : in out Boolean)
   with
     Pre  => Sections'First = 0 and then Deviations'First = 0 and then Heaps'First = 0 and then Records'First = 0
       and then Items'First = 0 and then Opaques'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Gap_Dev'First = 0 and then Word8_Dev'First = 0
       and then Word16_Dev'First = 0 and then Order'First = 0 and then By_Name'First = 0 and then Firsts'First = 0
       and then Sec_Rels'First = 0 and then Payloads'First = 0 and then Names'First = 0 and then Heap_Dev'First = 0
       and then Scopes'First = 0 and then B'First = 0 and then Laid_Out
               (Sections, Deviations, Pool, Files, Gap_Dev, Word8_Dev, Word16_Dev, Order, By_Name, Firsts, Sec_Rels,
                Payloads, Names, Shape)
       and then B'Length = Container_Spec.Total (Shape, Sections'Length)
       and then Sections'Length <= Ext_At'Length and then Sections'Length <= Ext_Len'Length,
     Post => (if Ok then
                Header_Image (File, Deviations, Pool, Files, Shape, Sections'Length, B)
                and then Data_Image (Sections, Deviations, Pool, Order, Gap_Dev, Sec_Rels, Payloads, B)
                and then Info_Parts
                           (Sections, Deviations, Pool, Files, Word8_Dev, Word16_Dev, Sec_Rels, By_Name, Firsts, Names,
                            Shape, B)
                and then (for all R in Sections'Range =>
                            Body_Image
                              (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len,
                               Heap_Dev, Sec_Rels, Payloads, R, B)))
   is
      N      : constant Big := Sections'Length;
      Pos    : Big;
      Headed : Byte_Array (B'Range) with Ghost;
      Dated  : Byte_Array (B'Range) with Ghost;
   begin
      if not Ok then
         return;
      end if;
      Write_Header (File, Deviations, Pool, Files, Shape, N, B, Pos, Ok);
      if not Ok then
         return;
      end if;
      Headed := B;
      Write_Data
        (Sections, Deviations, Heaps, Records, Items, Opaques, Pool, Ext, Ext_At, Ext_Len, Order, Gap_Dev, Heap_Dev,
         Sec_Rels, Payloads, Shape.Lead, Shape.Info, Scopes, B, Pos, Ok);
      if not Ok then
         return;
      end if;
      Header_Below (File, Deviations, Pool, Files, Shape, N, Headed, B);
      Dated := B;
      Write_Info
        (Sections, Deviations, Pool, Files, Word8_Dev, Word16_Dev, Sec_Rels, By_Name, Firsts, Names, Shape, B, Pos, Ok);
      if not Ok or else Pos /= B'Length then
         Ok := False;
         return;
      end if;
      Below_Less (Dated, B, Data_Offset + Shape.Lead, Shape.Info);
      Header_Below (File, Deviations, Pool, Files, Shape, N, Dated, B);
      Data_Below (Sections, Deviations, Pool, Order, Gap_Dev, Sec_Rels, Payloads, N, Shape.Info, Dated, B);
      Data_Whole (Sections, Deviations, Pool, Order, Gap_Dev, Sec_Rels, Payloads, Shape.Info, B);
      Bodies_Below
        (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap_Dev,
         Sec_Rels, Payloads, N, Shape.Info, Dated, B);
      Bodies_Whole
        (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap_Dev,
         Sec_Rels, Payloads, Shape.Info, B);
   end Write_Image;

   procedure Write
     (File       : Rows.File_Row;
      Sections   : Section_Array;
      Deviations : Deviation_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Opaques    : Opaque_Array;
      Type_Rows  : Type_Array;
      Word_Rows  : Word_Array;
      Text_Rows  : Text_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entry_Rows : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Type_Dev   : in out U32_Array;
      Pool       : Byte_Array;
      Ext        : Byte_Array;
      Ext_At     : U32_Array;
      Ext_Len    : U32_Array;
      Order      : in out U32_Array;
      By_Name    : in out U32_Array;
      Names      : in out U32_Array;
      Sec_Rels   : in out U32_Array;
      Gap_Dev    : in out U32_Array;
      Word8_Dev  : in out U32_Array;
      Word16_Dev : in out U32_Array;
      Payloads   : in out U32_Array;
      Heap_Dev   : in out U32_Array;
      Firsts     : in out U32_Array;
      Scopes     : in out U32_Array;
      Target     : in out Byte_Array;
      Files      : out File_Devs;
      Shape      : out Frame;
      Total      : out Big;
      State      : out Status)
   is
      N     : constant Big := Sections'Length;
      Fine  : Boolean;
      Large : Boolean;
   begin
      Total := 0;
      State := Ok;
      Files := [others => None];
      Shape := (Lead => 0, Info => 0, Blocks => 0, Named => 0, Names_Len => 0, Trailing => 0);
      if N > Ext_At'Length or else N > Ext_Len'Length or else N > Order'Length or else N > Names'Length
        or else N > By_Name'Length or else N > Sec_Rels'Length or else N > Gap_Dev'Length or else N > Word8_Dev'Length
        or else N > Word16_Dev'Length or else N > Payloads'Length or else Heaps'Length > Heap_Dev'Length
        or else N >= Firsts'Length
      then
         State := Invalid;
         return;
      end if;
      if Type_Rows'Length > Type_Dev'Length then
         State := Invalid;
         return;
      end if;
      Index_Body_Deviations (Deviations, Heaps'Length, Type_Rows'Length, Type_Dev, Heap_Dev, Fine);
      if not Fine then
         State := Invalid;
         return;
      end if;
      Measure_Payloads
        (Sections, Heaps, Records, Items, Opaques, Type_Rows, Word_Rows, Text_Rows, Pools, Maps, Entry_Rows, Heap_Types, Pool,
         Deviations, Type_Dev, Ext_Len, Payloads, State);
      if State /= Ok then
         return;
      end if;
      Container_Layout.Lay_Out
        (Sections, Deviations, Pool, Payloads, Files, Gap_Dev, Word8_Dev, Word16_Dev, Order, By_Name, Firsts, Sec_Rels,
         Names, Shape, Large, Fine);
      if not Fine then
         State := (if Large then Too_Large else Invalid);
         return;
      end if;
      Total := Container_Spec.Total (Shape, N);
      if Total > Target'Length then
         State := Too_Small;
         return;
      end if;
      Write_Typed
        (Sections, Type_Rows, Word_Rows, Text_Rows, Pools, Maps, Entry_Rows, Heap_Types, Type_Dev, Pool, Deviations,
         Ext_Len, Sec_Rels, Payloads, Target (0 .. Total - 1), Fine);
      Write_Image
        (File, Sections, Deviations, Heaps, Records, Items, Opaques, Pool, Ext, Ext_At, Ext_Len, Files, Gap_Dev,
         Word8_Dev, Word16_Dev, Order, By_Name, Firsts, Sec_Rels, Payloads, Names, Heap_Dev, Shape, Scopes,
         Target (0 .. Total - 1), Fine);
      if not Fine then
         State := Invalid;
         return;
      end if;
      Encodes_Pack
        (File, Sections, Deviations, Pool, Files, Gap_Dev, Word8_Dev, Word16_Dev, Order, By_Name, Firsts, Sec_Rels,
         Payloads, Names, Shape, Target (0 .. Total - 1));
   end Write;

   procedure Mark
     (Marks : in out Extent_Array; Count : in out Big; T : Table_Id; Row : Big; At_Offset : Big; Len : Big;
      Ok : in out Boolean; Field : U16 := No_Field)
   with
     Pre  => Marks'First = 0 and then Count in 0 .. Marks'Length,
     Post => Count in 0 .. Marks'Length
   is
   begin
      if not Ok or else Count = Marks'Length or else Row not in 0 .. U32_Last or else At_Offset not in 0 .. U32_Last
        or else Len not in 0 .. U32_Last
      then
         Ok := False;
         return;
      end if;
      Marks (Count) := (Table => Code (T), Field => Field, Row => U32 (Row), Start => U32 (At_Offset), Len => U32 (Len));
      Count := Count + 1;
   end Mark;

   procedure Mark_Items
     (Rec : Record_Row; Items : Item_Array; Start : Big; Marks : in out Extent_Array; Count : in out Big;
      Ok : in out Boolean)
   with
     Pre  => Items'First = 0 and then Marks'First = 0 and then Count in 0 .. Marks'Length
       and then Start in 0 .. U32_Last,
     Post => Count in 0 .. Marks'Length
   is
      Short : constant Boolean := Has (Rec.Form, Short_List);
      At_Item : Big := Start + (if Short then List_Items_At else List_Tag_At);
      One     : Big;
   begin
      if Rec.Extent > Max_List_Items or else Big (Rec.Value) + Big (Rec.Extent) > Items'Length then
         Ok := False;
         return;
      end if;
      for K in 0 .. Big (Rec.Extent) - 1 loop
         pragma Loop_Invariant (Count in 0 .. Marks'Length and then At_Item in 0 .. U32_Last + K * (1 + Wide_Oid_Len) + List_Items_At);
         One := (if Short then Short_Item_Len
                 elsif Items (Big (Rec.Value) + K).Kind = Code (Wide_Oid_Item) then 1 + Wide_Oid_Len
                 else Long_Item_Len);
         Mark (Marks, Count, T_Item, Big (Rec.Value) + K, At_Item, One, Ok);
         At_Item := At_Item + One;
      end loop;
   end Mark_Items;

   procedure Mark_Heap
     (Heap       : Heap_Row;
      Row        : Big;
      Body_At    : Big;
      Len        : Big;
      Length_Dev : U32;
      Records    : Record_Array;
      Items      : Item_Array;
      Scopes     : in out U32_Array;
      Marks      : in out Extent_Array;
      Count      : in out Big;
      Ok         : in out Boolean)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Scopes'First = 0 and then Marks'First = 0
       and then Count in 0 .. Marks'Length and then Body_At in 0 .. U32_Last and then Len >= 0,
     Post => Count in 0 .. Marks'Length
   is
      First       : constant Big := Big (Heap.Records_First);
      Last        : constant Big := First + Big (Heap.Records_Count);
      Pos         : Big;
      Scope_Count : Big := 0;
      Rec         : Record_Row;
      Open        : Record_Row;
      One         : Big;
   begin
      Mark (Marks, Count, T_Heap, Row, Body_At, Len, Ok);
      if Length_Dev /= None then
         Mark (Marks, Count, T_Deviation, Big (Length_Dev), Body_At, Length_Word, Ok);
      end if;
      if not Ok or else Last > Records'Length or else Body_At > U32_Last - Length_Word then
         Ok := False;
         return;
      end if;
      Pos := Body_At + Length_Word;
      for I in First .. Last - 1 loop
         pragma Loop_Invariant (Ok and then Count in 0 .. Marks'Length and then Pos in 0 .. U32_Last
                                and then Scope_Count in 0 .. Scopes'Length);
         while Scope_Count > 0 loop
            pragma Loop_Invariant (Pos in 0 .. U32_Last and then Scope_Count in 1 .. Scopes'Length);
            pragma Loop_Variant (Decreases => Scope_Count);
            if Big (Scopes (Scope_Count - 1)) >= Records'Length then
               Ok := False;
               return;
            end if;
            Open := Records (Big (Scopes (Scope_Count - 1)));
            exit when Big (Open.Scope_End) > I;
            Scope_Count := Scope_Count - 1;
            if not Has (Open.Form, Unclosed) then
               if Pos > U32_Last - Pair_Len then
                  Ok := False;
                  return;
               end if;
               Pos := Pos + Pair_Len;
            end if;
         end loop;
         Rec := Records (I);
         Heap_Write.Record_Len (Rec, Items, One, Ok);
         if not Ok or else One > U32_Last - Pos then
            Ok := False;
            return;
         end if;
         Mark (Marks, Count, T_Record, I, Pos, One, Ok);
         if Rec.Shape = Code (List) then
            Mark_Items (Rec, Items, Pos, Marks, Count, Ok);
         end if;
         if not Ok then
            return;
         end if;
         Pos := Pos + One;
         if Opens (Rec.Shape) then
            if Scope_Count >= Scopes'Length then
               Ok := False;
               return;
            end if;
            Scopes (Scope_Count) := U32 (I);
            Scope_Count := Scope_Count + 1;
         end if;
      end loop;
   end Mark_Heap;

   procedure Mark_Section
     (S          : Section_Row;
      Row        : Big;
      Pos        : Big;
      Len        : Big;
      External   : Boolean;
      Deviations : Deviation_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Type_Rows  : Type_Array;
      Word_Rows  : Word_Array;
      Text_Rows  : Text_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entry_Rows : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Type_Dev   : U32_Array;
      Pool       : Byte_Array;
      Heap_Dev   : U32_Array;
      Scopes     : in out U32_Array;
      Marks      : in out Extent_Array;
      Count      : in out Big;
      Ok         : in out Boolean)
   with
     Pre  => Deviations'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Type_Rows'First = 0 and then Word_Rows'First = 0 and then Text_Rows'First = 0 and then Pools'First = 0
       and then Maps'First = 0 and then Entry_Rows'First = 0 and then Heap_Types'First = 0 and then Type_Dev'First = 0
       and then Pool'First = 0 and then Heap_Dev'First = 0 and then Scopes'First = 0 and then Marks'First = 0
       and then Count in 0 .. Marks'Length and then Row >= 0 and then Pos >= 0 and then Len >= 0
       and then Heaps'Length <= Heap_Dev'Length,
     Post => Count in 0 .. Marks'Length
   is
   begin
      if not Ok or else Pos > U32_Last - Word - Len then
         Ok := False;
         return;
      end if;
      Mark (Marks, Count, T_Section, Row, Pos, Word + Len, Ok);
      if External then
         null;
      elsif S.Body_Table = Code (T_Heap) then
         if Big (S.Head) >= Heaps'Length then
            Ok := False;
            return;
         end if;
         Mark_Heap
           (Heaps (Big (S.Head)), Big (S.Head), Pos + Word, Len, Heap_Dev (Big (S.Head)), Records, Items, Scopes, Marks,
            Count, Ok);
      elsif S.Body_Table = Code (T_Opaque) then
         Mark (Marks, Count, T_Opaque, Big (S.Head), Pos + Word, Len, Ok);
      elsif Typed.Is_Typed (S.Body_Table) then
         declare
            Encoder  : Sink := (Pos => 0, Ok => True, Writing => False, Recording => True, Mark_Count => Count);
            No_Bytes : Byte_Array (0 .. 0) := [0];
         begin
            Typed.Encode_Section
              (S, Type_Rows, Word_Rows, Text_Rows, Pool, Deviations, Type_Dev, Pools, Maps, Entry_Rows, Heap_Types,
               Pos + Word, No_Bytes, Marks, Encoder);
            Count := Encoder.Mark_Count;
            Ok := Ok and then Encoder.Ok and then Encoder.Pos = Len and then No_Bytes (0) = 0;
         end;
      end if;
   end Mark_Section;

   procedure Body_Lengths
     (Sections   : Section_Array;
      Deviations : Deviation_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Opaques    : Opaque_Array;
      Type_Rows  : Type_Array;
      Word_Rows  : Word_Array;
      Text_Rows  : Text_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entry_Rows : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Type_Dev   : in out U32_Array;
      Heap_Dev   : in out U32_Array;
      Pool       : Byte_Array;
      Ext_Len    : U32_Array;
      Payloads   : in out U32_Array;
      State      : out Status)
   is
      Fine : Boolean;
   begin
      State := Ok;
      if Sections'Length > Ext_Len'Length or else Sections'Length > Payloads'Length
        or else Heaps'Length > Heap_Dev'Length or else Type_Rows'Length > Type_Dev'Length
      then
         State := Invalid;
         return;
      end if;
      Index_Body_Deviations (Deviations, Heaps'Length, Type_Rows'Length, Type_Dev, Heap_Dev, Fine);
      if not Fine then
         State := Invalid;
         return;
      end if;
      Measure_Payloads
        (Sections, Heaps, Records, Items, Opaques, Type_Rows, Word_Rows, Text_Rows, Pools, Maps, Entry_Rows, Heap_Types, Pool,
         Deviations, Type_Dev, Ext_Len, Payloads, State);
   end Body_Lengths;

   procedure Extents
     (Sections   : Section_Array;
      Deviations : Deviation_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Opaques    : Opaque_Array;
      Type_Rows  : Type_Array;
      Word_Rows  : Word_Array;
      Text_Rows  : Text_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entry_Rows : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Type_Dev   : in out U32_Array;
      Pool       : Byte_Array;
      Ext_Len    : U32_Array;
      Order      : in out U32_Array;
      By_Name    : in out U32_Array;
      Names      : in out U32_Array;
      Gap_Dev    : in out U32_Array;
      Word8_Dev  : in out U32_Array;
      Word16_Dev : in out U32_Array;
      Payloads   : in out U32_Array;
      Heap_Dev   : in out U32_Array;
      Sec_Rels   : in out U32_Array;
      Firsts     : in out U32_Array;
      Scopes     : in out U32_Array;
      Marks      : in out Extent_Array;
      Mark_Count : out Big;
      State      : out Status)
   is
      N         : constant Big := Sections'Length;
      Files     : File_Devs;
      Fine      : Boolean;
      Large     : Boolean;
      Shape     : Frame;
      R         : Big;
      Info      : Big;
      Desc      : Big;
   begin
      Mark_Count := 0;
      State := Ok;
      if N > Ext_Len'Length or else N > Order'Length or else N > Names'Length or else N > By_Name'Length
        or else N > Gap_Dev'Length or else N > Word8_Dev'Length or else N > Word16_Dev'Length
        or else N > Payloads'Length or else Heaps'Length > Heap_Dev'Length or else N > Sec_Rels'Length
        or else N >= Firsts'Length
      then
         State := Invalid;
         return;
      end if;
      if Type_Rows'Length > Type_Dev'Length then
         State := Invalid;
         return;
      end if;
      Index_Body_Deviations (Deviations, Heaps'Length, Type_Rows'Length, Type_Dev, Heap_Dev, Fine);
      if not Fine then
         State := Invalid;
         return;
      end if;
      Measure_Payloads
        (Sections, Heaps, Records, Items, Opaques, Type_Rows, Word_Rows, Text_Rows, Pools, Maps, Entry_Rows, Heap_Types, Pool,
         Deviations, Type_Dev, Ext_Len, Payloads, State);
      if State /= Ok then
         return;
      end if;
      Container_Layout.Lay_Out
        (Sections, Deviations, Pool, Payloads, Files, Gap_Dev, Word8_Dev, Word16_Dev, Order, By_Name, Firsts, Sec_Rels,
         Names, Shape, Large, Fine);
      if not Fine then
         State := (if Large then Too_Large else Invalid);
         return;
      end if;
      Mark (Marks, Mark_Count, T_File, 0, 0, Container_Spec.Total (Shape, N), Fine);
      Mark (Marks, Mark_Count, T_File, 0, Format_At, Format_Len, Fine, Field_Of (Format_Field));
      Mark (Marks, Mark_Count, T_File, 0, Kind_At, Word, Fine, Field_Of (Kind_Field));
      Mark (Marks, Mark_Count, T_File, 0, Creator_At, Word, Fine, Field_Of (Creator_Field));
      if Files (Data_Size) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Data_Size)), Data_Size_At, Word, Fine);
      end if;
      if Files (Data_Lead) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Data_Lead)), Data_Offset,
               Dev_Len (Deviations, Files (Data_Lead)), Fine);
      end if;
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Mark_Count in 0 .. Marks'Length);
         exit when not Fine;
         R := Big (Order (K));
         Mark_Section
           (Sections (R), R, Start_Of (Sec_Rels, R), Big (Payloads (R)), Ext_Len (R) /= None, Deviations, Heaps,
            Records, Items, Type_Rows, Word_Rows, Text_Rows, Pools, Maps, Entry_Rows, Heap_Types, Type_Dev, Pool,
            Heap_Dev, Scopes, Marks, Mark_Count, Fine);
         if Gap_Dev (R) /= None then
            Mark (Marks, Mark_Count, T_Deviation, Big (Gap_Dev (R)), End_Of (Sec_Rels, Payloads, R),
                  Dev_Len (Deviations, Gap_Dev (R)), Fine);
         end if;
      end loop;
      Info := Shape.Info;
      if Files (Header_Copy) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Header_Copy)), Info, Container.Header_Len, Fine);
      end if;
      if Files (Rules.Reserved_Words) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Rules.Reserved_Words)), Info + Reserved_At, Reserved_Len,
               Fine);
      end if;
      Desc := Info + Entries + Shape.Blocks * Entry_Size;
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (Mark_Count in 0 .. Marks'Length);
         if Word8_Dev (I) /= None then
            Mark (Marks, Mark_Count, T_Deviation, Big (Word8_Dev (I)), Desc + I * Descriptor_Size + Descriptor_Word8_At,
                  Word, Fine);
         end if;
         if Word16_Dev (I) /= None then
            Mark (Marks, Mark_Count, T_Deviation, Big (Word16_Dev (I)),
                  Desc + I * Descriptor_Size + Descriptor_Word16_At, Word, Fine);
         end if;
      end loop;
      if Files (Trailing_Bytes) /= None then
         Mark (Marks, Mark_Count, T_Deviation, Big (Files (Trailing_Bytes)), Info + Info_Size (Shape, N),
               Dev_Len (Deviations, Files (Trailing_Bytes)), Fine);
      end if;
      if not Fine then
         State := Invalid;
         return;
      end if;
      Sorting.Sort_Extents (Marks, Mark_Count);
   end Extents;

end Lw.Emit;
