with Lw.Octets;           use Lw.Octets;
with Lw.Build;            use Lw.Build;
with Lw.Declared_Layouts; use Lw.Declared_Layouts;

package body Lw.Bare_Tags is

   Word_Len : constant := 4;

   type Cursor is record
      At_Pos : Big;
      Ok     : Boolean;
   end record;

   procedure Read_Word (Data : Bytes; R : in out Cursor; Value : out U32) with
     Pre  => R.At_Pos in 0 .. Data'Length,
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

   procedure Add_Word (Words : in out Word_Table; W : in out Walk; Value : U32) with
     Pre  => W.Counts.Word_Count <= Words'Length,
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

   procedure Decode
     (Data       : Bytes;
      Pool       : Bytes;
      T          : Tag_Context;
      Types      : in out Type_Table;
      Words      : in out Word_Table;
      Texts      : in out Text_Table;
      Deviations : in out Deviation_Table;
      Pend_Row   : in out Lw.Words;
      Pend_At    : in out Lw.Words;
      Pend_End   : in out Lw.Words;
      Counts     : in out Tables;
      Steps      : in out Step_Count;
      Store      : in out Bytes;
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
      Tags    : U32;
      Value   : U32;
      Words_0 : constant Big := Counts.Word_Count;
      First   : constant Big := Count (Where, T_Tag_Entry);
      Image   : Row_Image;
      Elem    : Row_Image;
      Name    : Span;
      Finish  : Big;
      Added   : Boolean;
   begin
      Row := 0;
      Result := Faulted;
      Read_Word (Data, R, Objects);
      if not R.Ok or else Big (Objects) > Data'Length then
         return;
      end if;
      Outer :
      for K in 1 .. Big (Objects) loop
         pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                and then Ready (W) and then R.Ok and then R.At_Pos in 0 .. Data'Length);
         Tags := 1;
         if T.Diagram then
            Read_Word (Data, R, Value);
            exit Outer when not R.Ok;
            Add_Word (Words, W, Value);
            exit Outer when W.State /= Ok;
            Read_Word (Data, R, Tags);
            if R.Ok and then Big (Tags) > Data'Length then
               R.Ok := False;
            end if;
            exit Outer when not R.Ok;
            Add_Word (Words, W, Tags);
            exit Outer when W.State /= Ok;
         end if;
         for J in 1 .. Big (Tags) loop
            pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                   and then Ready (W) and then R.Ok and then R.At_Pos in 0 .. Data'Length);
            Read_Word (Data, R, Value);
            if R.Ok and then Big (Value) > Data'Length - R.At_Pos then
               R.Ok := False;
            end if;
            exit Outer when not R.Ok;
            Name := (First => U32 (T.Base + R.At_Pos), Len => Value);
            R.At_Pos := R.At_Pos + Big (Value);
            Variant_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, R.At_Pos, 0,
                         Finish);
            exit Outer when not Ready (W);
            if Finish < R.At_Pos then
               R.Ok := False;
               exit Outer;
            end if;
            Elem := Blank;
            Set_Span_Field (Elem, T_Tag_Entry, Entry_Name_Slot, Name);
            Set_Span_Field
              (Elem, T_Tag_Entry, Entry_Value_Slot,
               (First => U32 (T.Base + R.At_Pos), Len => U32 (Finish - R.At_Pos)));
            Append (Store, Where, T_Tag_Entry, Elem, Added);
            if not Added then
               W.State := No_Room;
               exit Outer;
            end if;
            R.At_Pos := Finish;
         end loop;
      end loop Outer;
      Counts := W.Counts;
      Steps := W.Steps;
      if W.State /= Ok then
         Result := No_Room;
         return;
      end if;
      if W.F.Failed or else not R.Ok then
         return;
      end if;
      Image := Blank_Of (T_Tag_Store, T.Section,
                         Form_Code (Tag_Store_Form'Pos (if T.Diagram then Diagram_Tags else Vi_Tags)));
      Set_Field (Image, T_Tag_Store, Tag_Framing_Slot, Form_Code (Framing'Pos (Bare)));
      Set_Rows (Image, T_Tag_Store, Tag_Objects_Slot, Words_0, Counts.Word_Count - Words_0);
      Set_Rows (Image, T_Tag_Store, Tag_Entries_Slot, First, Count (Where, T_Tag_Entry) - First);
      Set_Span_Field
        (Image, T_Tag_Store, Tag_Rest_Slot,
         (First => U32 (T.Base + R.At_Pos), Len => U32 (Data'Length - R.At_Pos)));
      Push (Store, Where, T_Tag_Store, Image, Row, Result);
   end Decode;

end Lw.Bare_Tags;
