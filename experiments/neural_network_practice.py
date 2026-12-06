#This is the self-built models#
#Model 1: Basic Logistic Regression
#Model 2: Small Transformer
#Model 3: CNN with Transformer
#Model 4: CNN

from xml.parsers.expat import model

import matplotlib.pyplot as plt
import pandas as pd
import numpy  as np
import torch
import sklearn

#1. Basic Logistic Regression

#use sklearn.linear_model.LogisticRegression to create a basic logistic regression model.
data = pd.read_csv('data.csv')
data.replace("?", np.nan, inplace=True)
data.dropna(inplace=True)
data = data.astype({"gold": int, "silver": int, "bronze": int})

data.replace({"gold": {0: 0, 1: 1}, "silver": {0: 0, 1: 1}, "bronze": {0: 0, 1: 1}}, inplace=True)
data.correlation(method='pearson', min_periods=1)
from sklearn.model_selection import train_test_split
x_train, x_test, y_train, y_test = train_test_split(data[[]], data.survived, test_size=0.2, random_state=0)
from sklearn.preprocessing import StandardScaler
sc = StandardScaler()
X_train = sc.fit_transform(x_train)
X_test = sc.transform(x_test)
#I want to visualize this normalized data after  using StandardScaler. I want to use matplotlib to visualize the data. I want to use a scatter plot to visualize the data. I want to use the first two features of the data to visualize the data. I want to use the first feature as the x-axis and the second feature as the y-axis. I want to use different colors for different classes. I want to use a legend to show which color corresponds to which class. I want to use a title for the plot. I want to use labels for the x-axis and y-axis. I want to use a grid for the plot. I want to use a tight layout for the plot. I want to save the plot as a png file. I want to show the plot.
plt.figure(figsize=(10,5))
plt.boxplot(X_train)
plt.title("Normalized training data")
plt.xlabel("Features")
plt.ylabel("Values")
plt.show()

from sklearn.standard_scaler import StandardScaler
model = LogisticRegression()
model.fit(X_train, Y_train)

from sklearn.metrics import metrics
predict_test = model.predict(X_test)
probabilities = model.predict_proba(X_test)[:, 1]
loss = metrics.log_loss(y_test, probabilities)


# Transformer Network. I am using a small transformer network


# This prepares six-decision sequences for the transformer.
import json
from pathlib import Path
from sklearn.preprocessing import StandardScaler
from tools.classifier_data.validate_classifiers import load_datasets, StructuredEncoder

root = Path("outputs/commander-comparison-v4-pilot-20261202/export")
ds = load_datasets([root], exclude_label_prefixes=("scripted:",))

test_group = "pilot-F-01-seed4390"
train = [w for w in ds["windows"] if w["group"] != test_group]
test = [w for w in ds["windows"] if w["group"] == test_group]
ids = {sid for w in train + test for sid in w["sample_ids"]}
records = {
    sid: json.loads(ds["samples_by_id"][sid]["structured_abs"].read_text(encoding="utf-8"))
    for sid in ids
}
train_ids = {sid for w in train for sid in w["sample_ids"]}

encoder = StructuredEncoder().fit([records[sid] for sid in train_ids])
X_train_raw, train_mask = encoder.encode_windows(train, records)
X_test_raw, test_mask = encoder.encode_windows(test, records)

scaler = StandardScaler().fit(X_train_raw[train_mask.astype(bool)])


def normalize(X, mask):
    n, width, features = X.shape
    scaled = scaler.transform(X.reshape(-1, features)).reshape(n, width, features)
    return scaled * mask[:, :, None]

X_train = normalize(X_train_raw, train_mask)
X_test = normalize(X_test_raw, test_mask)

classes = sorted({w["label"] for w in train})
label_to_id = {label: i for i, label in enumerate(classes)}
y_train = torch.tensor([label_to_id[w["label"]] for w in train], dtype=torch.long)
y_test = torch.tensor([label_to_id[w["label"]] for w in test], dtype=torch.long)

x_train = torch.tensor(X_train, dtype=torch.float32)
x_test = torch.tensor(X_test, dtype=torch.float32)
train_mask = torch.tensor(train_mask, dtype=torch.bool)
test_mask = torch.tensor(test_mask, dtype=torch.bool)















impo