with Lw.Octets;           use Lw.Octets;
with Lw.Build;            use Lw.Build;
with Lw.Row_Places;       use Lw.Row_Places;
with Lw.Variants;

package body Lw.Bare_Tags is

   Word_Len : constant := 4;

   type Cursor is record
      At_Pos : Big;
      Ok     : Boolean;
   end record;

   Icon_Tag : constant String := "NI_IconEditor";

   function Is_Icon_Tag (Data : Byte_Array; From : Big; Len : Big) return Boolean is
     (Len = Icon_Tag'Length
      and then (for all K in 0 .. Len - 1 => Data (From + K) = Character'Pos (Icon_Tag (Icon_Tag'First + Natural (K)))))
   with Pre => Data'First = 0 and then From >= 0 and then Len >= 0 and then From <= Data'Length - Len;

   procedure Read_Word (Data : Byte_Array; R : in out Cursor; Value : out U32) with
     Pre  => Data'First = 0 and then R.At_Pos in 0 .. Data'Length,
     Post => R.At_Pos in 0 .. Data'Length
   is
   begin
      Value := 0;
      if not R.Ok or else R.At_Pos > Data'Length - Word_Len then
         R.Ok := False;
         return;
      end if;
      Value := Be32 (Data, R.At_Pos);
      R.At_Pos := R.At_Pos + Word_Len;
   end Read_Word;

   procedure Add_Word (Words : in out Word_Array; W : in out Walk; Value : U32) with
     Pre  => Words'First = 0 and then W.Counts.Word_Count <= Words'Length,
     Post => W.Counts.Word_Count <= Words'Length and then W.Counts.Type_Count = W'Old.Counts.Type_Count
       and then W.Counts.Text_Count = W'Old.Counts.Text_Count
       and then W.Counts.Deviation_Count = W'Old.Counts.Deviation_Count
       and then W.Counts.Pending_Count = W'Old.Counts.Pending_Count and then W.F = W'Old.F
   is
   begin
      if W.Counts.Word_Count >= Words'Length then
         W.State := No_Room;
         return;
      end if;
      Words (W.Counts.Word_Count) := (Value => Value);
      W.Counts.Word_Count := W.Counts.Word_Count + 1;
   end Add_Word;

   procedure Length_Value
     (C          : Context;
      T          : Tag_Context;
      Icon       : Boolean;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Pool_Count : in out Length;
      W          : in out Walk;
      R          : in out Cursor;
      Elem       : in out Row_Image;
      Store      : in out Byte_Array;
      Where      : in out Region_Map)
   with
     Pre  => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then R.Ok and then R.At_Pos in 0 .. Data'Length and then Pool_Count <= Pools'Length,
     Post => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then R.At_Pos in 0 .. Data'Length and then Pool_Count <= Pools'Length
   is
      Len    : U32;
      Stop   : Big;
      Row    : Big;
      Finish : Big;
      Framed : Boolean;
      Saved  : constant Fault_State := W.F;
   begin
      Read_Word (Data, R, Len);
      if R.Ok and then Big (Len) > Data'Length - R.At_Pos then
         R.Ok := False;
      end if;
      if not R.Ok then
         return;
      end if;
      Stop := R.At_Pos + Big (Len);
      W.F := (Failed => False, At_Pos => 0);
      Lw.Variants.Decode
        (C, W, Data (0 .. Stop - 1), Pool, T.Section, R.At_Pos, True, Icon, Types, Words, Texts, Deviations, Pend_Row,
         Pend_At, Pend_End, Type_Dev, Pools, Pool_Count, Store, Where, Row, Finish, Framed);
      if W.State /= Ok then
         return;
      end if;
      W.F := Saved;
      if Framed then
         Set_Rows (Elem, T_Tag_Entry, Tag_Entry_Slot (F_Variant), Row, 1);
      else
         Set_Span_Field (Elem, T_Tag_Entry, Tag_Entry_Slot (F_Value), (First => U32 (C.Base + R.At_Pos), Len => Len));
      end if;
      R.At_Pos := (if Framed then Finish else Stop);
   end Length_Value;

   procedure Bare_Value
     (C          : Context;
      T          : Tag_Context;
      Diagram    : Boolean;
      Icon       : Boolean;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Pool_Count : in out Length;
      W          : in out Walk;
      R          : in out Cursor;
      Elem       : in out Row_Image;
      Store      : in out Byte_Array;
      Where      : in out Region_Map)
   with
     Pre  => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then R.Ok and then R.At_Pos in 0 .. Data'Length and then Pool_Count <= Pools'Length,
     Post => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then R.At_Pos in 0 .. Data'Length and then Pool_Count <= Pools'Length
   is
      Row    : Big := 0;
      Finish : Big := R.At_Pos;
      Framed : Boolean := False;
   begin
      if not Diagram then
         Lw.Variants.Decode
           (C, W, Data, Pool, T.Section, R.At_Pos, False, Icon, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End,
            Type_Dev, Pools, Pool_Count, Store, Where, Row, Finish, Framed);
         if W.State /= Ok then
            return;
         end if;
      end if;
      if Framed then
         Set_Rows (Elem, T_Tag_Entry, Tag_Entry_Slot (F_Variant), Row, 1);
      else
         Variant_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, R.At_Pos, 0, Finish);
         if not Ready (W) then
            return;
         end if;
         if Finish < R.At_Pos then
            R.Ok := False;
            return;
         end if;
         Set_Span_Field
           (Elem, T_Tag_Entry, Tag_Entry_Slot (F_Value), (First => U32 (C.Base + R.At_Pos), Len => U32 (Finish - R.At_Pos)));
      end if;
      R.At_Pos := Finish;
   end Bare_Value;

   procedure Read_Entry
     (C          : Context;
      T          : Tag_Context;
      Diagram    : Boolean;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Pool_Count : in out Length;
      W          : in out Walk;
      R          : in out Cursor;
      Store      : in out Byte_Array;
      Where      : in out Region_Map)
   with
     Pre  => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then R.Ok and then R.At_Pos in 0 .. Data'Length and then Pool_Count <= Pools'Length,
     Post => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then R.At_Pos in 0 .. Data'Length and then Pool_Count <= Pools'Length
   is
      Value : U32;
      Elem  : Row_Image;
      Added : Boolean;
      Icon  : Boolean;
   begin
      Read_Word (Data, R, Value);
      if R.Ok and then Big (Value) > Data'Length - R.At_Pos then
         R.Ok := False;
      end if;
      if not R.Ok then
         return;
      end if;
      Elem := Blank;
      Set_Span_Field (Elem, T_Tag_Entry, Tag_Entry_Slot (F_Name), (First => U32 (C.Base + R.At_Pos), Len => Value));
      Icon := not Diagram and then Is_Icon_Tag (Data, R.At_Pos, Big (Value));
      R.At_Pos := R.At_Pos + Big (Value);
      if T.Frame = Length_Framed then
         Length_Value
           (C, T, Icon, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Type_Dev, Pools,
            Pool_Count, W,
            R, Elem, Store, Where);
      else
         Bare_Value
           (C, T, Diagram, Icon, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Type_Dev, Pools,
            Pool_Count, W, R, Elem, Store, Where);
      end if;
      if not R.Ok or else not Ready (W) then
         return;
      end if;
      Append (Store, Where, T_Tag_Entry, Elem, Added);
      if not Added then
         W.State := No_Room;
      end if;
   end Read_Entry;

   procedure Read_Head
     (C          : Context;
      Data       : Byte_Array;
      Types      : Type_Array;
      Words      : in out Word_Array;
      Texts      : Text_Array;
      Deviations : Deviation_Array;
      Pend_Row   : U32_Array;
      Pend_At    : U32_Array;
      Pend_End   : U32_Array;
      W          : in out Walk;
      R          : in out Cursor;
      Tags       : out U32)
   with
     Pre  => Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then R.At_Pos in 0 .. Data'Length,
     Post => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then R.At_Pos in 0 .. Data'Length
   is
      Value : U32;
   begin
      Read_Word (Data, R, Value);
      Tags := 0;
      if not R.Ok then
         return;
      end if;
      Add_Word (Words, W, Value);
      if W.State /= Ok then
         return;
      end if;
      Read_Word (Data, R, Tags);
      if R.Ok and then Big (Tags) > Data'Length then
         R.Ok := False;
      end if;
      if not R.Ok then
         return;
      end if;
      Add_Word (Words, W, Tags);
   end Read_Head;

   procedure Read_Object
     (C          : Context;
      T          : Tag_Context;
      Diagram    : Boolean;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Pool_Count : in out Length;
      W          : in out Walk;
      R          : in out Cursor;
      Store      : in out Byte_Array;
      Where      : in out Region_Map)
   with
     Pre  => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then R.Ok and then R.At_Pos in 0 .. Data'Length and then Pool_Count <= Pools'Length,
     Post => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then R.At_Pos in 0 .. Data'Length and then Pool_Count <= Pools'Length
   is
      Tags : U32 := 1;
   begin
      if Diagram then
         Read_Head (C, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, W, R, Tags);
         if not R.Ok or else not Ready (W) then
            return;
         end if;
      end if;
      for J in 1 .. Big (Tags) loop
         pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                and then Ready (W) and then R.Ok and then R.At_Pos in 0 .. Data'Length
                                and then Pool_Count <= Pools'Length);
         Read_Entry
           (C, T, Diagram, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Type_Dev, Pools,
            Pool_Count, W, R, Store, Where);
         exit when not R.Ok or else not Ready (W);
      end loop;
   end Read_Object;

   procedure Push_Store
     (T          : Tag_Context;
      Data_Len   : Length;
      At_Pos     : Big;
      Words_0    : Length;
      Word_Count : Length;
      First      : Length;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Row        : out Big;
      Result     : out Outcome)
   with
     Pre  => At_Pos in 0 .. Data_Len and then Data_Len <= U32_Last - T.Base
   is
      Image : Row_Image := Blank_Of (T_Tag_Store, T.Section,
                                     Form_Code (Tag_Store_Form'Pos (if T.Diagram then Diagram_Tags else Vi_Tags)));
   begin
      Set_Field (Image, T_Tag_Store, Tag_Store_Slot (F_Framing), Form_Code (Framing'Pos (T.Frame)));
      Set_Rows (Image, T_Tag_Store, Tag_Store_Slot (F_Objects), Words_0, (if T.Diagram then Word_Count - Words_0 else 0));
      Set_Rows (Image, T_Tag_Store, Tag_Store_Slot (F_Entries), First, Count (Where, T_Tag_Entry) - First);
      Set_Span_Field
        (Image, T_Tag_Store, Tag_Store_Slot (F_Rest), (First => U32 (T.Base + At_Pos), Len => U32 (Data_Len - At_Pos)));
      Push (Store, Where, T_Tag_Store, Image, Row, Result);
   end Push_Store;

   procedure Decode
     (Data       : Byte_Array;
      Pool       : Byte_Array;
      T          : Tag_Context;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Type_Dev   : in out U32_Array;
      Pools      : in out Pool_Array;
      Pool_Count : in out Length;
      Counts     : in out Tables;
      Steps      : in out Step_Count;
      Store      : in out Byte_Array;
      Where      : in out Region_Map;
      Row        : out Big;
      Result     : out Outcome)
   is
      C       : constant Context :=
        (Base      => T.Base,
         Saved     => Version_Of (T.Version),
         Pooled    => No_Scope,
         Top_Known => False,
         Top_First => 0,
         Top_Count => 0,
         Flattened => True);
      W       : Walk := (Steps => Steps, F => (Failed => False, At_Pos => 0), Counts => Counts, State => Ok);
      R       : Cursor := (At_Pos => 0, Ok => True);
      Objects : U32;
      Words_0 : constant Big := Counts.Word_Count;
      First   : constant Big := Count (Where, T_Tag_Entry);
   begin
      Row := 0;
      Result := Faulted;
      Read_Word (Data, R, Objects);
      if not R.Ok or else Big (Objects) > Data'Length then
         return;
      end if;
      for K in 1 .. Big (Objects) loop
         pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                and then Ready (W) and then R.Ok and then R.At_Pos in 0 .. Data'Length
                                and then Pool_Count <= Pools'Length);
         Read_Object
           (C, T, T.Diagram, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Type_Dev, Pools,
            Pool_Count, W, R, Store, Where);
         exit when not R.Ok or else not Ready (W);
      end loop;
      Counts := W.Counts;
      Steps := W.Steps;
      if W.State /= Ok then
         Result := No_Room;
         return;
      end if;
      if W.F.Failed or else not R.Ok then
         return;
      end if;
      Push_Store (T, Data'Length, R.At_Pos, Words_0, Counts.Word_Count, First, Store, Where, Row, Result);
   end Decode;

end Lw.Bare_Tags;
