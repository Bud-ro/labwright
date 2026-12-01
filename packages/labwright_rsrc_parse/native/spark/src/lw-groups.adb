with Lw.Counting;

package body Lw.Groups is

   use Lw.Consistency;
   use type Lw.Tables.Ref_Row;
   use type Lw.Tables.Plot_Name_Row;
   use type Lw.Tables.Plot_Color_Row;

   function Sized (Rows : Offset; Owners : Offset) return Boolean is (Rows <= U32_Last and then Owners <= U32_Last);

   function Ref_Owner (R : Tables.Ref_Row) return U32 is (R.Owner);

   package Ref_Counts is new Lw.Counting (Tables.Ref_Row, Tables.Ref_Rows, Ref_Owner);

   function Refs_Kept (Before : Object_Table; After : Object_Table) return Boolean is
     (Before'Length = After'Length and then (for all Row in After'Range => Same_But_Refs (Before (Row), After (Row))));

   function Refs_Counted (Buckets : Object_Table; Source : Ref_Table; Upto : Offset) return Boolean is
     (for all O in Buckets'Range => Refs_End (Buckets, O) = Ref_Counts.Count (Source, O, Upto))
   with Ghost, Pre => Ref_Counts.Countable (Source, Upto);

   function Refs_Started (Buckets : Object_Table; Source : Ref_Table; Upto : Offset) return Boolean is
     (for all O in Buckets'Range =>
        Refs_End (Buckets, O) = Ref_Counts.Below (Source, O, Source'Length) + Ref_Counts.Count (Source, O, Upto))
   with Ghost, Pre => Ref_Counts.Countable (Source, Upto);

   function Ref_In (R : Tables.Ref_Row; Owner : Offset) return Boolean is
     (Offset (R.Owner) = Owner);

   function Ref_Bucket (Target : Ref_Table; From : Offset; To : Offset; Owner : Offset) return Boolean with
     Ghost,
     Post =>
       Ref_Bucket'Result
       = (for all T in From .. To - 1 => T in Target'Range and then Ref_In (Target (T), Owner));

   function Ref_Bucket (Target : Ref_Table; From : Offset; To : Offset; Owner : Offset) return Boolean is
     (for all T in From .. To - 1 => T in Target'Range and then Ref_In (Target (T), Owner));

   procedure Tally_Refs (Buckets : in out Object_Table; Source : Ref_Table) with
     Pre  => Sized (Source'Length, Buckets'Length) and then Refs_Owned (Source, Buckets'Length),
     Post => Refs_Counted (Buckets, Source, Source'Length) and then Refs_Kept (Buckets'Old, Buckets)
   is
      Before : constant Object_Table := Buckets with Ghost;
      Owner  : Offset;
   begin
      for Row in Buckets'Range loop
         Buckets (Row).Refs_End := 0;
         pragma Loop_Invariant (for all R in 0 .. Row => Buckets (R).Refs_End = 0);
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Refs (Before (R), Buckets (R)));
      end loop;
      for Row in Source'Range loop
         Owner := Offset (Source (Row).Owner);
         Buckets (Owner).Refs_End := Buckets (Owner).Refs_End + 1;
         pragma Loop_Invariant (Refs_Counted (Buckets, Source, Row + 1));
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Refs (Before (R), Buckets (R)));
      end loop;
   end Tally_Refs;

   procedure Refs_Apart (Buckets : Object_Table; Source : Ref_Table; Row : Offset) with
     Ghost,
     Pre  =>
       Sized (Source'Length, Buckets'Length)
       and then Row < Source'Length
       and then Offset (Source (Row).Owner) < Buckets'Length
       and then Refs_Started (Buckets, Source, Row),
     Post =>
       Refs_End (Buckets, Offset (Source (Row).Owner)) < Source'Length
       and then Refs_End (Buckets, Offset (Source (Row).Owner)) < Source'Length
       and then (for all O in 0 .. Offset (Source (Row).Owner) - 1 => Refs_End (Buckets, O) <= Refs_End (Buckets, Offset (Source (Row).Owner)))
       and then
         (for all O in Offset (Source (Row).Owner) + 1 .. Buckets'Last =>
            Refs_End (Buckets, Offset (Source (Row).Owner)) < Ref_Counts.Below (Source, O, Source'Length))
   is
      N     : constant Offset := Source'Length;
      Owner : constant Offset := Offset (Source (Row).Owner);
   begin
      Ref_Counts.Count_Grows (Source, Owner, Row + 1, N);
      Ref_Counts.Below_Step (Source, Owner, N);
      pragma Assert (Refs_End (Buckets, Owner) < Ref_Counts.Below (Source, Owner + 1, N));
      for O in 0 .. Owner - 1 loop
         Ref_Counts.Count_Grows (Source, O, Row, N);
         Ref_Counts.Below_Step (Source, O, N);
         Ref_Counts.Below_Orders (Source, O + 1, Owner, N);
         pragma Loop_Invariant (for all P in 0 .. O => Refs_End (Buckets, P) <= Refs_End (Buckets, Owner));
      end loop;
      for O in Owner + 1 .. Buckets'Last loop
         Ref_Counts.Below_Orders (Source, Owner + 1, O, N);
         pragma Loop_Invariant
           (for all P in Owner + 1 .. O => Refs_End (Buckets, Owner) < Ref_Counts.Below (Source, P, N));
      end loop;
   end Refs_Apart;

   procedure Refs_Start_Next (Before : Object_Table; After : Object_Table; Source : Ref_Table; Row : Offset) with
     Ghost,
     Pre  =>
       Sized (Source'Length, Before'Length)
       and then Before'Length = After'Length
       and then Row < Source'Length
       and then Offset (Source (Row).Owner) < Before'Length
       and then Refs_Started (Before, Source, Row)
       and then Refs_End (After, Offset (Source (Row).Owner)) = Refs_End (Before, Offset (Source (Row).Owner)) + 1
       and then (for all O in After'Range => (if O /= Offset (Source (Row).Owner) then Refs_End (After, O) = Refs_End (Before, O))),
     Post => Refs_Started (After, Source, Row + 1)
   is
      N : constant Offset := Source'Length;
   begin
      Ref_Counts.Count_Steps (Source, Before'Length, Row);
      for O in After'Range loop
         pragma
           Loop_Invariant
             (for all P in 0 .. O =>
                Refs_End (After, P) = Ref_Counts.Below (Source, P, N) + Ref_Counts.Count (Source, P, Row + 1));
      end loop;
   end Refs_Start_Next;

   procedure Ref_Bucket_Next
     (Earlier : Ref_Table;
      Target  : Ref_Table;
      From    : Offset;
      To      : Offset;
      Owner   : Offset;
      Slot    : Offset;
      Grows   : Boolean)
   with
     Ghost,
     Pre  =>
       Earlier'Length = Target'Length
       and then Ref_Bucket (Earlier, From, To, Owner)
       and then (for all T in Target'Range => (if T /= Slot then Target (T) = Earlier (T)))
       and then
         (if Grows
          then
            Slot = To
            and then Slot in Target'Range
            and then Ref_In (Target (Slot), Owner)
          else Slot < From or else Slot >= To),
     Post => Ref_Bucket (Target, From, (if Grows then To + 1 else To), Owner)
   is
   begin
      null;
   end Ref_Bucket_Next;

   procedure Refs_Bucket_Next
     (Before  : Object_Table;
      After   : Object_Table;
      Source  : Ref_Table;
      Earlier : Ref_Table;
      Target  : Ref_Table;
      Row     : Offset)
   with
     Ghost,
     Pre  =>
       Sized (Source'Length, Before'Length)
       and then Before'Length = After'Length
       and then Earlier'Length = Source'Length
       and then Target'Length = Source'Length
       and then Row < Source'Length
       and then Offset (Source (Row).Owner) < Before'Length
       and then
         (for all O in Before'Range =>
            Ref_Bucket (Earlier, Ref_Counts.Below (Source, O, Source'Length), Refs_End (Before, O), O))
       and then Refs_End (Before, Offset (Source (Row).Owner)) < Source'Length
       and then (for all O in 0 .. Offset (Source (Row).Owner) - 1 => Refs_End (Before, O) <= Refs_End (Before, Offset (Source (Row).Owner)))
       and then
         (for all O in Offset (Source (Row).Owner) + 1 .. Before'Last =>
            Refs_End (Before, Offset (Source (Row).Owner)) < Ref_Counts.Below (Source, O, Source'Length))
       and then Target (Refs_End (Before, Offset (Source (Row).Owner))) = Source (Row)
       and then (for all T in Target'Range => (if T /= Refs_End (Before, Offset (Source (Row).Owner)) then Target (T) = Earlier (T)))
       and then Refs_End (After, Offset (Source (Row).Owner)) = Refs_End (Before, Offset (Source (Row).Owner)) + 1
       and then (for all O in After'Range => (if O /= Offset (Source (Row).Owner) then Refs_End (After, O) = Refs_End (Before, O))),
     Post =>
       (for all O in After'Range =>
          Ref_Bucket (Target, Ref_Counts.Below (Source, O, Source'Length), Refs_End (After, O), O))
   is
      N     : constant Offset := Source'Length;
      Owner : constant Offset := Offset (Source (Row).Owner);
      Slot  : constant Offset := Refs_End (Before, Owner);
   begin
      for O in After'Range loop
         Ref_Bucket_Next
           (Earlier, Target, Ref_Counts.Below (Source, O, N), Refs_End (Before, O), O, Slot, O = Owner);
         pragma
           Loop_Invariant
             (for all P in 0 .. O => Ref_Bucket (Target, Ref_Counts.Below (Source, P, N), Refs_End (After, P), P));
      end loop;
   end Refs_Bucket_Next;

   procedure Start_Refs (Buckets : in out Object_Table; Source : Ref_Table) with
     Pre  => Sized (Source'Length, Buckets'Length) and then Refs_Counted (Buckets, Source, Source'Length),
     Post => Refs_Started (Buckets, Source, 0) and then Refs_Kept (Buckets'Old, Buckets)
   is
      N      : constant Offset := Source'Length with Ghost;
      Before : constant Object_Table := Buckets with Ghost;
      Next   : U32 := 0;
      Size   : U32;
   begin
      Ref_Counts.Below_None (Source, N);
      for Row in Buckets'Range loop
         Size := Buckets (Row).Refs_End;
         Buckets (Row).Refs_End := Next;
         Ref_Counts.Below_Step (Source, Row, N);
         Next := Next + Size;
         pragma Loop_Invariant (Offset (Next) = Ref_Counts.Below (Source, Row + 1, N));
         pragma Loop_Invariant (for all O in 0 .. Row => Refs_End (Buckets, O) = Ref_Counts.Below (Source, O, N));
         pragma
           Loop_Invariant
             (for all O in Row + 1 .. Buckets'Last => Refs_End (Buckets, O) = Ref_Counts.Count (Source, O, N));
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Refs (Before (R), Buckets (R)));
      end loop;
   end Start_Refs;

   procedure Place_Refs (Buckets : in out Object_Table; Source : Ref_Table; Target : in out Ref_Table) with
     Pre  =>
       Source'Length = Target'Length
       and then Sized (Source'Length, Buckets'Length)
       and then Refs_Owned (Source, Buckets'Length)
       and then Refs_Started (Buckets, Source, 0),
     Post =>
       Refs_Started (Buckets, Source, Source'Length)
       and then
         (for all O in Buckets'Range =>
            Ref_Bucket (Target, Ref_Counts.Below (Source, O, Source'Length), Refs_End (Buckets, O), O))
       and then Refs_Kept (Buckets'Old, Buckets)
   is
      Before  : constant Object_Table := Buckets with Ghost;
      Held    : Object_Table := Buckets with Ghost;
      Earlier : Ref_Table := Target with Ghost;
      Owner   : Offset;
      Slot    : Offset;
   begin
      pragma
        Assert
          (for all O in Buckets'Range =>
             Ref_Bucket (Target, Ref_Counts.Below (Source, O, Source'Length), Refs_End (Buckets, O), O));
      for Row in Source'Range loop
         Held := Buckets;
         Earlier := Target;
         Owner := Offset (Source (Row).Owner);
         Slot := Refs_End (Buckets, Owner);
         Refs_Apart (Buckets, Source, Row);
         Target (Slot) := Source (Row);
         Buckets (Owner).Refs_End := Buckets (Owner).Refs_End + 1;
         pragma
           Assert
             (for all O in Buckets'Range => (if O /= Owner then Refs_End (Buckets, O) = Refs_End (Held, O)));
         pragma Assert (Refs_End (Buckets, Owner) = Refs_End (Held, Owner) + 1);
         Refs_Start_Next (Held, Buckets, Source, Row);
         Refs_Bucket_Next (Held, Buckets, Source, Earlier, Target, Row);
         pragma Loop_Invariant (Refs_Started (Buckets, Source, Row + 1));
         pragma
           Loop_Invariant
             (for all O in Buckets'Range =>
                Ref_Bucket (Target, Ref_Counts.Below (Source, O, Source'Length), Refs_End (Buckets, O), O));
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Refs (Before (R), Buckets (R)));
      end loop;
   end Place_Refs;

   procedure Refs_Are_Grouped (Objects : Object_Table; Source : Ref_Table; Target : Ref_Table) with
     Ghost,
     Pre  =>
       Source'Length = Target'Length
       and then Sized (Source'Length, Objects'Length)
       and then Refs_Owned (Source, Objects'Length)
       and then Refs_Started (Objects, Source, Source'Length)
       and then
         (for all O in Objects'Range =>
            Ref_Bucket (Target, Ref_Counts.Below (Source, O, Source'Length), Refs_End (Objects, O), O)),
     Post =>
       Refs_Tiled (Objects, Target'Length)
       and then Refs_Grouped (Objects, Target)
       and then Refs_Owned (Target, Objects'Length)
   is
      N : constant Offset := Source'Length;
   begin
      Ref_Counts.Below_None (Source, N);
      Ref_Counts.Below_All (Source, Objects'Length, N);
      for O in Objects'Range loop
         Ref_Counts.Below_Step (Source, O, N);
         pragma Assert (Ref_Bucket (Target, Ref_Counts.Below (Source, O, N), Refs_End (Objects, O), O));
         pragma Loop_Invariant (Refs_End (Objects, O) = Ref_Counts.Below (Source, O + 1, N));
         pragma Loop_Invariant (for all P in 0 .. O => Refs_First (Objects, P) = Ref_Counts.Below (Source, P, N));
         pragma
           Loop_Invariant
             (for all P in 0 .. O =>
                Refs_First (Objects, P) <= Refs_End (Objects, P) and then Refs_End (Objects, P) <= N);
         pragma
           Loop_Invariant (for all T in 0 .. Refs_End (Objects, O) - 1 => Offset (Target (T).Owner) < Objects'Length);
         pragma
           Loop_Invariant
             (for all P in 0 .. O =>
                (for all T in Refs_First (Objects, P) .. Refs_End (Objects, P) - 1 =>
                   T in Target'Range and then Offset (Target (T).Owner) = P));
      end loop;
      pragma Assert (if Objects'Length > 0 then Refs_End (Objects, Objects'Last) = N);
      pragma Assert (Refs_Tiled (Objects, N));
      pragma Assert (Refs_Grouped (Objects, Target));
   end Refs_Are_Grouped;

   procedure Links_Kept
     (Before : Object_Table; After : Object_Table; Bounds : Offset; Colors : Offset; Details : Offset) is
   begin
      null;
   end Links_Kept;

   procedure Group_Refs (Objects : in out Object_Table; Source : Ref_Table; Target : in out Ref_Table) is
   begin
      Tally_Refs (Objects, Source);
      Start_Refs (Objects, Source);
      Place_Refs (Objects, Source, Target);
      Refs_Are_Grouped (Objects, Source, Target);
   end Group_Refs;

   function Name_Owner (R : Tables.Plot_Name_Row) return U32 is (R.Owner);

   package Name_Counts is new Lw.Counting (Tables.Plot_Name_Row, Tables.Plot_Name_Rows, Name_Owner);

   function Name_Count (Buckets : Graph_Table; Row : Offset) return Offset is (Offset (Buckets (Row).Plot_Names_Count)) with
     Pre => Row in Buckets'Range;

   function Names_Kept (Before : Graph_Table; After : Graph_Table) return Boolean is
     (Before'Length = After'Length and then (for all Row in After'Range => Same_But_Names (Before (Row), After (Row))));

   function Names_Counted (Buckets : Graph_Table; Source : Plot_Name_Table; Upto : Offset) return Boolean is
     (for all O in Buckets'Range => Name_Count (Buckets, O) = Name_Counts.Count (Source, O, Upto))
   with Ghost, Pre => Name_Counts.Countable (Source, Upto);

   function Names_Started (Buckets : Graph_Table; Source : Plot_Name_Table; Upto : Offset) return Boolean is
     (for all O in Buckets'Range =>
        Names_First (Buckets, O) = Name_Counts.Below (Source, O, Source'Length)
        and then Names_End (Buckets, O) = Name_Counts.Below (Source, O, Source'Length) + Name_Counts.Count (Source, O, Upto))
   with Ghost, Pre => Name_Counts.Countable (Source, Upto);

   function Name_In (R : Tables.Plot_Name_Row; Owner : Offset; Strings : Offset) return Boolean is
     (Offset (R.Owner) = Owner and then Span_Within (R.Text_At, R.Text_Len, Strings));

   function Name_Bucket (Target : Plot_Name_Table; From : Offset; To : Offset; Owner : Offset; Strings : Offset) return Boolean with
     Ghost,
     Post =>
       Name_Bucket'Result
       = (for all T in From .. To - 1 => T in Target'Range and then Name_In (Target (T), Owner, Strings));

   function Name_Bucket (Target : Plot_Name_Table; From : Offset; To : Offset; Owner : Offset; Strings : Offset) return Boolean is
     (for all T in From .. To - 1 => T in Target'Range and then Name_In (Target (T), Owner, Strings));

   procedure Tally_Names (Buckets : in out Graph_Table; Source : Plot_Name_Table) with
     Pre  => Sized (Source'Length, Buckets'Length) and then (for all R in Source'Range => Offset (Source (R).Owner) < Buckets'Length),
     Post => Names_Counted (Buckets, Source, Source'Length) and then Names_Kept (Buckets'Old, Buckets)
   is
      Before : constant Graph_Table := Buckets with Ghost;
      Owner  : Offset;
   begin
      for Row in Buckets'Range loop
         Buckets (Row).Plot_Names_Count := 0;
         pragma Loop_Invariant (for all R in 0 .. Row => Buckets (R).Plot_Names_Count = 0);
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Names (Before (R), Buckets (R)));
      end loop;
      for Row in Source'Range loop
         Owner := Offset (Source (Row).Owner);
         Buckets (Owner).Plot_Names_Count := Buckets (Owner).Plot_Names_Count + 1;
         pragma Loop_Invariant (Names_Counted (Buckets, Source, Row + 1));
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Names (Before (R), Buckets (R)));
      end loop;
   end Tally_Names;

   procedure Names_Apart (Buckets : Graph_Table; Source : Plot_Name_Table; Row : Offset) with
     Ghost,
     Pre  =>
       Sized (Source'Length, Buckets'Length)
       and then Row < Source'Length
       and then Offset (Source (Row).Owner) < Buckets'Length
       and then Names_Started (Buckets, Source, Row),
     Post =>
       Names_End (Buckets, Offset (Source (Row).Owner)) < Source'Length
       and then Name_Count (Buckets, Offset (Source (Row).Owner)) < Source'Length
       and then (for all O in 0 .. Offset (Source (Row).Owner) - 1 => Names_End (Buckets, O) <= Names_End (Buckets, Offset (Source (Row).Owner)))
       and then
         (for all O in Offset (Source (Row).Owner) + 1 .. Buckets'Last =>
            Names_End (Buckets, Offset (Source (Row).Owner)) < Name_Counts.Below (Source, O, Source'Length))
   is
      N     : constant Offset := Source'Length;
      Owner : constant Offset := Offset (Source (Row).Owner);
   begin
      Name_Counts.Count_Grows (Source, Owner, Row + 1, N);
      Name_Counts.Below_Step (Source, Owner, N);
      pragma Assert (Names_End (Buckets, Owner) < Name_Counts.Below (Source, Owner + 1, N));
      for O in 0 .. Owner - 1 loop
         Name_Counts.Count_Grows (Source, O, Row, N);
         Name_Counts.Below_Step (Source, O, N);
         Name_Counts.Below_Orders (Source, O + 1, Owner, N);
         pragma Loop_Invariant (for all P in 0 .. O => Names_End (Buckets, P) <= Names_End (Buckets, Owner));
      end loop;
      for O in Owner + 1 .. Buckets'Last loop
         Name_Counts.Below_Orders (Source, Owner + 1, O, N);
         pragma Loop_Invariant
           (for all P in Owner + 1 .. O => Names_End (Buckets, Owner) < Name_Counts.Below (Source, P, N));
      end loop;
   end Names_Apart;

   procedure Names_Start_Next (Before : Graph_Table; After : Graph_Table; Source : Plot_Name_Table; Row : Offset) with
     Ghost,
     Pre  =>
       Sized (Source'Length, Before'Length)
       and then Before'Length = After'Length
       and then Row < Source'Length
       and then Offset (Source (Row).Owner) < Before'Length
       and then Names_Started (Before, Source, Row)
       and then Names_End (After, Offset (Source (Row).Owner)) = Names_End (Before, Offset (Source (Row).Owner)) + 1
       and then (for all O in After'Range => (if O /= Offset (Source (Row).Owner) then Names_End (After, O) = Names_End (Before, O)))
       and then (for all O in After'Range => Names_First (After, O) = Names_First (Before, O)),
     Post => Names_Started (After, Source, Row + 1)
   is
      N : constant Offset := Source'Length;
   begin
      Name_Counts.Count_Steps (Source, Before'Length, Row);
      for O in After'Range loop
         pragma
           Loop_Invariant
             (for all P in 0 .. O =>
                Names_First (After, P) = Name_Counts.Below (Source, P, Source'Length)
                and then Names_End (After, P) = Name_Counts.Below (Source, P, N) + Name_Counts.Count (Source, P, Row + 1));
      end loop;
   end Names_Start_Next;

   procedure Name_Bucket_Next
     (Earlier : Plot_Name_Table;
      Target  : Plot_Name_Table;
      From    : Offset;
      To      : Offset;
      Owner   : Offset;
      Slot    : Offset;
      Grows   : Boolean; Strings : Offset)
   with
     Ghost,
     Pre  =>
       Earlier'Length = Target'Length
       and then Name_Bucket (Earlier, From, To, Owner, Strings)
       and then (for all T in Target'Range => (if T /= Slot then Target (T) = Earlier (T)))
       and then
         (if Grows
          then
            Slot = To
            and then Slot in Target'Range
            and then Name_In (Target (Slot), Owner, Strings)
          else Slot < From or else Slot >= To),
     Post => Name_Bucket (Target, From, (if Grows then To + 1 else To), Owner, Strings)
   is
   begin
      null;
   end Name_Bucket_Next;

   procedure Names_Bucket_Next
     (Before  : Graph_Table;
      After   : Graph_Table;
      Source  : Plot_Name_Table;
      Earlier : Plot_Name_Table;
      Target  : Plot_Name_Table;
      Row     : Offset; Strings : Offset)
   with
     Ghost,
     Pre  =>
       Sized (Source'Length, Before'Length)
       and then Before'Length = After'Length
       and then Earlier'Length = Source'Length
       and then Target'Length = Source'Length
       and then Row < Source'Length
       and then Offset (Source (Row).Owner) < Before'Length
       and then Span_Within (Source (Row).Text_At, Source (Row).Text_Len, Strings)
       and then
         (for all O in Before'Range =>
            Name_Bucket (Earlier, Name_Counts.Below (Source, O, Source'Length), Names_End (Before, O), O, Strings))
       and then Names_End (Before, Offset (Source (Row).Owner)) < Source'Length
       and then (for all O in 0 .. Offset (Source (Row).Owner) - 1 => Names_End (Before, O) <= Names_End (Before, Offset (Source (Row).Owner)))
       and then
         (for all O in Offset (Source (Row).Owner) + 1 .. Before'Last =>
            Names_End (Before, Offset (Source (Row).Owner)) < Name_Counts.Below (Source, O, Source'Length))
       and then Target (Names_End (Before, Offset (Source (Row).Owner))) = Source (Row)
       and then (for all T in Target'Range => (if T /= Names_End (Before, Offset (Source (Row).Owner)) then Target (T) = Earlier (T)))
       and then Names_End (After, Offset (Source (Row).Owner)) = Names_End (Before, Offset (Source (Row).Owner)) + 1
       and then (for all O in After'Range => (if O /= Offset (Source (Row).Owner) then Names_End (After, O) = Names_End (Before, O))),
     Post =>
       (for all O in After'Range =>
          Name_Bucket (Target, Name_Counts.Below (Source, O, Source'Length), Names_End (After, O), O, Strings))
   is
      N     : constant Offset := Source'Length;
      Owner : constant Offset := Offset (Source (Row).Owner);
      Slot  : constant Offset := Names_End (Before, Owner);
   begin
      for O in After'Range loop
         Name_Bucket_Next
           (Earlier, Target, Name_Counts.Below (Source, O, N), Names_End (Before, O), O, Slot, O = Owner, Strings);
         pragma
           Loop_Invariant
             (for all P in 0 .. O => Name_Bucket (Target, Name_Counts.Below (Source, P, N), Names_End (After, P), P, Strings));
      end loop;
   end Names_Bucket_Next;

   procedure Start_Names (Buckets : in out Graph_Table; Source : Plot_Name_Table) with
     Pre  => Sized (Source'Length, Buckets'Length) and then Names_Counted (Buckets, Source, Source'Length),
     Post => Names_Started (Buckets, Source, 0) and then Names_Kept (Buckets'Old, Buckets)
   is
      N      : constant Offset := Source'Length with Ghost;
      Before : constant Graph_Table := Buckets with Ghost;
      Next   : U32 := 0;
      Size   : U32;
   begin
      Name_Counts.Below_None (Source, N);
      for Row in Buckets'Range loop
         Size := Buckets (Row).Plot_Names_Count;
         Buckets (Row).Plot_Names_First := Next;
         Buckets (Row).Plot_Names_Count := 0;
         pragma Assert (Names_First (Buckets, Row) = Name_Counts.Below (Source, Row, N));
         pragma Assert (Name_Count (Buckets, Row) = 0);
         Name_Counts.Below_Step (Source, Row, N);
         Next := Next + Size;
         pragma Loop_Invariant (Offset (Next) = Name_Counts.Below (Source, Row + 1, N));
         pragma
           Loop_Invariant
             (for all O in 0 .. Row =>
                Names_First (Buckets, O) = Name_Counts.Below (Source, O, N) and then Name_Count (Buckets, O) = 0);
         pragma
           Loop_Invariant
             (for all O in Row + 1 .. Buckets'Last => Name_Count (Buckets, O) = Name_Counts.Count (Source, O, N));
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Names (Before (R), Buckets (R)));
      end loop;
   end Start_Names;

   procedure Place_Names (Buckets : in out Graph_Table; Source : Plot_Name_Table; Target : in out Plot_Name_Table; Strings : Offset) with
     Pre  =>
       Source'Length = Target'Length
       and then Sized (Source'Length, Buckets'Length)
       and then Plot_Names_Owned (Source, Buckets'Length, Strings)
       and then Names_Started (Buckets, Source, 0),
     Post =>
       Names_Started (Buckets, Source, Source'Length)
       and then
         (for all O in Buckets'Range =>
            Name_Bucket (Target, Name_Counts.Below (Source, O, Source'Length), Names_End (Buckets, O), O, Strings))
       and then Names_Kept (Buckets'Old, Buckets)
   is
      Before  : constant Graph_Table := Buckets with Ghost;
      Held    : Graph_Table := Buckets with Ghost;
      Earlier : Plot_Name_Table := Target with Ghost;
      Owner   : Offset;
      Slot    : Offset;
   begin
      pragma
        Assert
          (for all O in Buckets'Range =>
             Name_Bucket (Target, Name_Counts.Below (Source, O, Source'Length), Names_End (Buckets, O), O, Strings));
      for Row in Source'Range loop
         Held := Buckets;
         Earlier := Target;
         Owner := Offset (Source (Row).Owner);
         Slot := Names_End (Buckets, Owner);
         Names_Apart (Buckets, Source, Row);
         Target (Slot) := Source (Row);
         Buckets (Owner).Plot_Names_Count := Buckets (Owner).Plot_Names_Count + 1;
         pragma
           Assert
             (for all O in Buckets'Range => (if O /= Owner then Names_End (Buckets, O) = Names_End (Held, O)));
         pragma Assert (for all O in Buckets'Range => Names_First (Buckets, O) = Names_First (Held, O));
         pragma Assert (Names_End (Buckets, Owner) = Names_End (Held, Owner) + 1);
         Names_Start_Next (Held, Buckets, Source, Row);
         Names_Bucket_Next (Held, Buckets, Source, Earlier, Target, Row, Strings);
         pragma Loop_Invariant (Names_Started (Buckets, Source, Row + 1));
         pragma
           Loop_Invariant
             (for all O in Buckets'Range =>
                Name_Bucket (Target, Name_Counts.Below (Source, O, Source'Length), Names_End (Buckets, O), O, Strings));
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Names (Before (R), Buckets (R)));
      end loop;
   end Place_Names;

   procedure Names_Are_Grouped (Graphs : Graph_Table; Source : Plot_Name_Table; Target : Plot_Name_Table; Strings : Offset) with
     Ghost,
     Pre  =>
       Source'Length = Target'Length
       and then Sized (Source'Length, Graphs'Length)
       and then Plot_Names_Owned (Source, Graphs'Length, Strings)
       and then Names_Started (Graphs, Source, Source'Length)
       and then
         (for all O in Graphs'Range =>
            Name_Bucket (Target, Name_Counts.Below (Source, O, Source'Length), Names_End (Graphs, O), O, Strings)),
     Post => Names_Tiled (Graphs, Target'Length) and then Plot_Names_Grouped (Graphs, Target, Strings)
   is
      N : constant Offset := Source'Length;
   begin
      Name_Counts.Below_None (Source, N);
      Name_Counts.Below_All (Source, Graphs'Length, N);
      for O in Graphs'Range loop
         Name_Counts.Below_Step (Source, O, N);
         pragma Assert (Name_Bucket (Target, Name_Counts.Below (Source, O, N), Names_End (Graphs, O), O, Strings));
         pragma Loop_Invariant (Names_End (Graphs, O) = Name_Counts.Below (Source, O + 1, N));
         pragma
           Loop_Invariant
             (for all P in 0 .. O => Names_First (Graphs, P) = (if P = 0 then 0 else Names_End (Graphs, P - 1)));
         pragma
           Loop_Invariant
             (for all P in 0 .. O =>
                (for all T in Names_First (Graphs, P) .. Names_End (Graphs, P) - 1 =>
                   T in Target'Range and then Name_In (Target (T), P, Strings)));
      end loop;
      pragma Assert (if Graphs'Length > 0 then Names_End (Graphs, Graphs'Last) = N);
      pragma Assert (Names_Tiled (Graphs, N));
      pragma Assert (Plot_Names_Grouped (Graphs, Target, Strings));
   end Names_Are_Grouped;

   procedure Group_Plot_Names (Graphs : in out Graph_Table; Source : Plot_Name_Table; Target : in out Plot_Name_Table; Strings : Offset) with
     Pre  =>
       Source'Length = Target'Length
       and then Sized (Source'Length, Graphs'Length)
       and then Plot_Names_Owned (Source, Graphs'Length, Strings),
     Post =>
       Names_Tiled (Graphs, Target'Length)
       and then Plot_Names_Grouped (Graphs, Target, Strings)
       and then Names_Kept (Graphs'Old, Graphs)
   is
   begin
      Tally_Names (Graphs, Source);
      Start_Names (Graphs, Source);
      Place_Names (Graphs, Source, Target, Strings);
      Names_Are_Grouped (Graphs, Source, Target, Strings);
   end Group_Plot_Names;

   function Color_Owner (R : Tables.Plot_Color_Row) return U32 is (R.Owner);

   package Color_Counts is new Lw.Counting (Tables.Plot_Color_Row, Tables.Plot_Color_Rows, Color_Owner);

   function Color_Count (Buckets : Graph_Table; Row : Offset) return Offset is (Offset (Buckets (Row).Plot_Colors_Count)) with
     Pre => Row in Buckets'Range;

   function Colors_Kept (Before : Graph_Table; After : Graph_Table) return Boolean is
     (Before'Length = After'Length and then (for all Row in After'Range => Same_But_Colors (Before (Row), After (Row))));

   function Colors_Counted (Buckets : Graph_Table; Source : Plot_Color_Table; Upto : Offset) return Boolean is
     (for all O in Buckets'Range => Color_Count (Buckets, O) = Color_Counts.Count (Source, O, Upto))
   with Ghost, Pre => Color_Counts.Countable (Source, Upto);

   function Colors_Started (Buckets : Graph_Table; Source : Plot_Color_Table; Upto : Offset) return Boolean is
     (for all O in Buckets'Range =>
        Colors_First (Buckets, O) = Color_Counts.Below (Source, O, Source'Length)
        and then Colors_End (Buckets, O) = Color_Counts.Below (Source, O, Source'Length) + Color_Counts.Count (Source, O, Upto))
   with Ghost, Pre => Color_Counts.Countable (Source, Upto);

   function Color_In (R : Tables.Plot_Color_Row; Owner : Offset) return Boolean is
     (Offset (R.Owner) = Owner);

   function Color_Bucket (Target : Plot_Color_Table; From : Offset; To : Offset; Owner : Offset) return Boolean with
     Ghost,
     Post =>
       Color_Bucket'Result
       = (for all T in From .. To - 1 => T in Target'Range and then Color_In (Target (T), Owner));

   function Color_Bucket (Target : Plot_Color_Table; From : Offset; To : Offset; Owner : Offset) return Boolean is
     (for all T in From .. To - 1 => T in Target'Range and then Color_In (Target (T), Owner));

   procedure Tally_Colors (Buckets : in out Graph_Table; Source : Plot_Color_Table) with
     Pre  => Sized (Source'Length, Buckets'Length) and then Plot_Colors_Owned (Source, Buckets'Length),
     Post => Colors_Counted (Buckets, Source, Source'Length) and then Colors_Kept (Buckets'Old, Buckets)
   is
      Before : constant Graph_Table := Buckets with Ghost;
      Owner  : Offset;
   begin
      for Row in Buckets'Range loop
         Buckets (Row).Plot_Colors_Count := 0;
         pragma Loop_Invariant (for all R in 0 .. Row => Buckets (R).Plot_Colors_Count = 0);
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Colors (Before (R), Buckets (R)));
      end loop;
      for Row in Source'Range loop
         Owner := Offset (Source (Row).Owner);
         Buckets (Owner).Plot_Colors_Count := Buckets (Owner).Plot_Colors_Count + 1;
         pragma Loop_Invariant (Colors_Counted (Buckets, Source, Row + 1));
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Colors (Before (R), Buckets (R)));
      end loop;
   end Tally_Colors;

   procedure Colors_Apart (Buckets : Graph_Table; Source : Plot_Color_Table; Row : Offset) with
     Ghost,
     Pre  =>
       Sized (Source'Length, Buckets'Length)
       and then Row < Source'Length
       and then Offset (Source (Row).Owner) < Buckets'Length
       and then Colors_Started (Buckets, Source, Row),
     Post =>
       Colors_End (Buckets, Offset (Source (Row).Owner)) < Source'Length
       and then Color_Count (Buckets, Offset (Source (Row).Owner)) < Source'Length
       and then (for all O in 0 .. Offset (Source (Row).Owner) - 1 => Colors_End (Buckets, O) <= Colors_End (Buckets, Offset (Source (Row).Owner)))
       and then
         (for all O in Offset (Source (Row).Owner) + 1 .. Buckets'Last =>
            Colors_End (Buckets, Offset (Source (Row).Owner)) < Color_Counts.Below (Source, O, Source'Length))
   is
      N     : constant Offset := Source'Length;
      Owner : constant Offset := Offset (Source (Row).Owner);
   begin
      Color_Counts.Count_Grows (Source, Owner, Row + 1, N);
      Color_Counts.Below_Step (Source, Owner, N);
      pragma Assert (Colors_End (Buckets, Owner) < Color_Counts.Below (Source, Owner + 1, N));
      for O in 0 .. Owner - 1 loop
         Color_Counts.Count_Grows (Source, O, Row, N);
         Color_Counts.Below_Step (Source, O, N);
         Color_Counts.Below_Orders (Source, O + 1, Owner, N);
         pragma Loop_Invariant (for all P in 0 .. O => Colors_End (Buckets, P) <= Colors_End (Buckets, Owner));
      end loop;
      for O in Owner + 1 .. Buckets'Last loop
         Color_Counts.Below_Orders (Source, Owner + 1, O, N);
         pragma Loop_Invariant
           (for all P in Owner + 1 .. O => Colors_End (Buckets, Owner) < Color_Counts.Below (Source, P, N));
      end loop;
   end Colors_Apart;

   procedure Colors_Start_Next (Before : Graph_Table; After : Graph_Table; Source : Plot_Color_Table; Row : Offset) with
     Ghost,
     Pre  =>
       Sized (Source'Length, Before'Length)
       and then Before'Length = After'Length
       and then Row < Source'Length
       and then Offset (Source (Row).Owner) < Before'Length
       and then Colors_Started (Before, Source, Row)
       and then Colors_End (After, Offset (Source (Row).Owner)) = Colors_End (Before, Offset (Source (Row).Owner)) + 1
       and then (for all O in After'Range => (if O /= Offset (Source (Row).Owner) then Colors_End (After, O) = Colors_End (Before, O)))
       and then (for all O in After'Range => Colors_First (After, O) = Colors_First (Before, O)),
     Post => Colors_Started (After, Source, Row + 1)
   is
      N : constant Offset := Source'Length;
   begin
      Color_Counts.Count_Steps (Source, Before'Length, Row);
      for O in After'Range loop
         pragma
           Loop_Invariant
             (for all P in 0 .. O =>
                Colors_First (After, P) = Color_Counts.Below (Source, P, Source'Length)
                and then Colors_End (After, P) = Color_Counts.Below (Source, P, N) + Color_Counts.Count (Source, P, Row + 1));
      end loop;
   end Colors_Start_Next;

   procedure Color_Bucket_Next
     (Earlier : Plot_Color_Table;
      Target  : Plot_Color_Table;
      From    : Offset;
      To      : Offset;
      Owner   : Offset;
      Slot    : Offset;
      Grows   : Boolean)
   with
     Ghost,
     Pre  =>
       Earlier'Length = Target'Length
       and then Color_Bucket (Earlier, From, To, Owner)
       and then (for all T in Target'Range => (if T /= Slot then Target (T) = Earlier (T)))
       and then
         (if Grows
          then
            Slot = To
            and then Slot in Target'Range
            and then Color_In (Target (Slot), Owner)
          else Slot < From or else Slot >= To),
     Post => Color_Bucket (Target, From, (if Grows then To + 1 else To), Owner)
   is
   begin
      null;
   end Color_Bucket_Next;

   procedure Colors_Bucket_Next
     (Before  : Graph_Table;
      After   : Graph_Table;
      Source  : Plot_Color_Table;
      Earlier : Plot_Color_Table;
      Target  : Plot_Color_Table;
      Row     : Offset)
   with
     Ghost,
     Pre  =>
       Sized (Source'Length, Before'Length)
       and then Before'Length = After'Length
       and then Earlier'Length = Source'Length
       and then Target'Length = Source'Length
       and then Row < Source'Length
       and then Offset (Source (Row).Owner) < Before'Length
       and then
         (for all O in Before'Range =>
            Color_Bucket (Earlier, Color_Counts.Below (Source, O, Source'Length), Colors_End (Before, O), O))
       and then Colors_End (Before, Offset (Source (Row).Owner)) < Source'Length
       and then (for all O in 0 .. Offset (Source (Row).Owner) - 1 => Colors_End (Before, O) <= Colors_End (Before, Offset (Source (Row).Owner)))
       and then
         (for all O in Offset (Source (Row).Owner) + 1 .. Before'Last =>
            Colors_End (Before, Offset (Source (Row).Owner)) < Color_Counts.Below (Source, O, Source'Length))
       and then Target (Colors_End (Before, Offset (Source (Row).Owner))) = Source (Row)
       and then (for all T in Target'Range => (if T /= Colors_End (Before, Offset (Source (Row).Owner)) then Target (T) = Earlier (T)))
       and then Colors_End (After, Offset (Source (Row).Owner)) = Colors_End (Before, Offset (Source (Row).Owner)) + 1
       and then (for all O in After'Range => (if O /= Offset (Source (Row).Owner) then Colors_End (After, O) = Colors_End (Before, O))),
     Post =>
       (for all O in After'Range =>
          Color_Bucket (Target, Color_Counts.Below (Source, O, Source'Length), Colors_End (After, O), O))
   is
      N     : constant Offset := Source'Length;
      Owner : constant Offset := Offset (Source (Row).Owner);
      Slot  : constant Offset := Colors_End (Before, Owner);
   begin
      for O in After'Range loop
         Color_Bucket_Next
           (Earlier, Target, Color_Counts.Below (Source, O, N), Colors_End (Before, O), O, Slot, O = Owner);
         pragma
           Loop_Invariant
             (for all P in 0 .. O => Color_Bucket (Target, Color_Counts.Below (Source, P, N), Colors_End (After, P), P));
      end loop;
   end Colors_Bucket_Next;

   procedure Start_Colors (Buckets : in out Graph_Table; Source : Plot_Color_Table) with
     Pre  => Sized (Source'Length, Buckets'Length) and then Colors_Counted (Buckets, Source, Source'Length),
     Post => Colors_Started (Buckets, Source, 0) and then Colors_Kept (Buckets'Old, Buckets)
   is
      N      : constant Offset := Source'Length with Ghost;
      Before : constant Graph_Table := Buckets with Ghost;
      Next   : U32 := 0;
      Size   : U32;
   begin
      Color_Counts.Below_None (Source, N);
      for Row in Buckets'Range loop
         Size := Buckets (Row).Plot_Colors_Count;
         Buckets (Row).Plot_Colors_First := Next;
         Buckets (Row).Plot_Colors_Count := 0;
         pragma Assert (Colors_First (Buckets, Row) = Color_Counts.Below (Source, Row, N));
         pragma Assert (Color_Count (Buckets, Row) = 0);
         Color_Counts.Below_Step (Source, Row, N);
         Next := Next + Size;
         pragma Loop_Invariant (Offset (Next) = Color_Counts.Below (Source, Row + 1, N));
         pragma
           Loop_Invariant
             (for all O in 0 .. Row =>
                Colors_First (Buckets, O) = Color_Counts.Below (Source, O, N) and then Color_Count (Buckets, O) = 0);
         pragma
           Loop_Invariant
             (for all O in Row + 1 .. Buckets'Last => Color_Count (Buckets, O) = Color_Counts.Count (Source, O, N));
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Colors (Before (R), Buckets (R)));
      end loop;
   end Start_Colors;

   procedure Place_Colors (Buckets : in out Graph_Table; Source : Plot_Color_Table; Target : in out Plot_Color_Table) with
     Pre  =>
       Source'Length = Target'Length
       and then Sized (Source'Length, Buckets'Length)
       and then Plot_Colors_Owned (Source, Buckets'Length)
       and then Colors_Started (Buckets, Source, 0),
     Post =>
       Colors_Started (Buckets, Source, Source'Length)
       and then
         (for all O in Buckets'Range =>
            Color_Bucket (Target, Color_Counts.Below (Source, O, Source'Length), Colors_End (Buckets, O), O))
       and then Colors_Kept (Buckets'Old, Buckets)
   is
      Before  : constant Graph_Table := Buckets with Ghost;
      Held    : Graph_Table := Buckets with Ghost;
      Earlier : Plot_Color_Table := Target with Ghost;
      Owner   : Offset;
      Slot    : Offset;
   begin
      pragma
        Assert
          (for all O in Buckets'Range =>
             Color_Bucket (Target, Color_Counts.Below (Source, O, Source'Length), Colors_End (Buckets, O), O));
      for Row in Source'Range loop
         Held := Buckets;
         Earlier := Target;
         Owner := Offset (Source (Row).Owner);
         Slot := Colors_End (Buckets, Owner);
         Colors_Apart (Buckets, Source, Row);
         Target (Slot) := Source (Row);
         Buckets (Owner).Plot_Colors_Count := Buckets (Owner).Plot_Colors_Count + 1;
         pragma
           Assert
             (for all O in Buckets'Range => (if O /= Owner then Colors_End (Buckets, O) = Colors_End (Held, O)));
         pragma Assert (for all O in Buckets'Range => Colors_First (Buckets, O) = Colors_First (Held, O));
         pragma Assert (Colors_End (Buckets, Owner) = Colors_End (Held, Owner) + 1);
         Colors_Start_Next (Held, Buckets, Source, Row);
         Colors_Bucket_Next (Held, Buckets, Source, Earlier, Target, Row);
         pragma Loop_Invariant (Colors_Started (Buckets, Source, Row + 1));
         pragma
           Loop_Invariant
             (for all O in Buckets'Range =>
                Color_Bucket (Target, Color_Counts.Below (Source, O, Source'Length), Colors_End (Buckets, O), O));
         pragma Loop_Invariant (for all R in Buckets'Range => Same_But_Colors (Before (R), Buckets (R)));
      end loop;
   end Place_Colors;

   procedure Colors_Are_Grouped (Graphs : Graph_Table; Source : Plot_Color_Table; Target : Plot_Color_Table) with
     Ghost,
     Pre  =>
       Source'Length = Target'Length
       and then Sized (Source'Length, Graphs'Length)
       and then Plot_Colors_Owned (Source, Graphs'Length)
       and then Colors_Started (Graphs, Source, Source'Length)
       and then
         (for all O in Graphs'Range =>
            Color_Bucket (Target, Color_Counts.Below (Source, O, Source'Length), Colors_End (Graphs, O), O)),
     Post => Colors_Tiled (Graphs, Target'Length) and then Plot_Colors_Grouped (Graphs, Target)
   is
      N : constant Offset := Source'Length;
   begin
      Color_Counts.Below_None (Source, N);
      Color_Counts.Below_All (Source, Graphs'Length, N);
      for O in Graphs'Range loop
         Color_Counts.Below_Step (Source, O, N);
         pragma Assert (Color_Bucket (Target, Color_Counts.Below (Source, O, N), Colors_End (Graphs, O), O));
         pragma Loop_Invariant (Colors_End (Graphs, O) = Color_Counts.Below (Source, O + 1, N));
         pragma
           Loop_Invariant
             (for all P in 0 .. O => Colors_First (Graphs, P) = (if P = 0 then 0 else Colors_End (Graphs, P - 1)));
         pragma
           Loop_Invariant
             (for all P in 0 .. O =>
                (for all T in Colors_First (Graphs, P) .. Colors_End (Graphs, P) - 1 =>
                   T in Target'Range and then Color_In (Target (T), P)));
      end loop;
      pragma Assert (if Graphs'Length > 0 then Colors_End (Graphs, Graphs'Last) = N);
      pragma Assert (Colors_Tiled (Graphs, N));
      pragma Assert (Plot_Colors_Grouped (Graphs, Target));
   end Colors_Are_Grouped;

   procedure Group_Plot_Colors (Graphs : in out Graph_Table; Source : Plot_Color_Table; Target : in out Plot_Color_Table) with
     Pre  =>
       Source'Length = Target'Length
       and then Sized (Source'Length, Graphs'Length)
       and then Plot_Colors_Owned (Source, Graphs'Length),
     Post =>
       Colors_Tiled (Graphs, Target'Length)
       and then Plot_Colors_Grouped (Graphs, Target)
       and then Colors_Kept (Graphs'Old, Graphs)
   is
   begin
      Tally_Colors (Graphs, Source);
      Start_Colors (Graphs, Source);
      Place_Colors (Graphs, Source, Target);
      Colors_Are_Grouped (Graphs, Source, Target);
   end Group_Plot_Colors;

   procedure Names_Survive
     (Before : Graph_Table; After : Graph_Table; Names : Plot_Name_Table; Strings : Offset)
   with
     Ghost,
     Pre  =>
       Colors_Kept (Before, After)
       and then Names_Tiled (Before, Names'Length)
       and then Plot_Names_Grouped (Before, Names, Strings),
     Post => Names_Tiled (After, Names'Length) and then Plot_Names_Grouped (After, Names, Strings)
   is
   begin
      pragma Assert (for all Row in After'Range => Names_First (After, Row) = Names_First (Before, Row));
      pragma Assert (for all Row in After'Range => Names_End (After, Row) = Names_End (Before, Row));
   end Names_Survive;

   procedure Group_Plots
     (Graphs       : in out Graph_Table;
      Name_Source  : Plot_Name_Table;
      Names        : in out Plot_Name_Table;
      Color_Source : Plot_Color_Table;
      Colors       : in out Plot_Color_Table;
      Strings      : Offset)
   is
      Named : Graph_Table (Graphs'Range) with Ghost;
   begin
      Group_Plot_Names (Graphs, Name_Source, Names, Strings);
      Named := Graphs;
      Group_Plot_Colors (Graphs, Color_Source, Colors);
      Names_Survive (Named, Graphs, Names, Strings);
   end Group_Plots;

end Lw.Groups;
